"""Network guard for the native desktop integration runner. MIT, AtomHop."""
import argparse
import hashlib
import os
from pathlib import Path
import select
import signal
import socket
import subprocess
import sys
import tempfile
import time


def read(args, empty_ok=False):
    proc = subprocess.run(args, capture_output=True, timeout=3)
    if proc.returncode not in ((0, 1) if empty_ok else (0,)):
        raise RuntimeError(f"read-only baseline failed for {Path(args[0]).name}")
    return proc.stdout


def baseline(pids):
    # Compare fingerprints only. Proxy URLs, interface names and process names
    # stay local and never appear in test output.
    proxy = read(["/usr/sbin/scutil", "--proxy"])
    route = read(["/sbin/route", "-n", "get", "default"], empty_ok=True)
    stable = [l.strip() for l in route.splitlines() if l.strip().startswith(
        (b"interface:", b"gateway:", b"destination:"))]
    parts = [proxy, b"\n".join(stable)]
    if pids:
        # Keep all data in memory. A resolver change or provider replacement
        # also aborts this lab, even if the local TCP listener is unchanged.
        dns = read(["/usr/sbin/scutil", "--dns"])
        parts.append(b"\n".join(row.strip() for row in dns.splitlines()
                               if row.strip().startswith((b"nameserver[", b"domain ", b"search domain["))))
        entries = read(["/usr/bin/systemextensionsctl", "list"])
        parts.append(b"\n".join(sorted(line for line in entries.splitlines()
                                      if any(v in line.lower() for v in (b"atomhop", b"dihomo", b"proxybridge")))))
        route6 = read(["/sbin/route", "-n", "get", "-inet6", "default"], empty_ok=True)
        parts.append(b"\n".join(row.strip() for row in route6.splitlines()
                               if row.strip().startswith((b"interface:", b"gateway:", b"destination:"))))
    for pid in pids:
        parts.append(read(["/bin/ps", "-p", str(pid), "-o", "pid=,lstart="]))
        lines = read(["/usr/sbin/lsof", "-nP", "-a", "-p", str(pid),
                      "-iTCP", "-sTCP:LISTEN", "-Fn"], empty_ok=True)
        parts.append(b"\n".join(sorted(lines.splitlines())))
    return hashlib.sha256(b"\0".join(parts)).digest()


def terminate_group(process):
    # start_new_session creates a unique session and group. Never search by
    # program name or follow process IDs supplied by the application.
    if process.pid <= 1 or process.pid == os.getpgrp():
        raise RuntimeError("refusing to touch caller process group")
    try:
        os.killpg(process.pid, signal.SIGTERM)
        deadline = time.monotonic() + .75
        while time.monotonic() < deadline:
            process.poll()
            os.killpg(process.pid, 0)
            time.sleep(.05)
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    process.wait(timeout=4)


# Run outside both the supervisor's and the worker's process groups. EOF
# means the supervisor died. Only an explicit acknowledgement disarms it.
DEADMAN = """
import os, select, signal, sys, time
fd, group, limit, ready = map(int, sys.argv[1:])
assert group > 1 and group != os.getpgrp()
os.write(ready, b'R')
os.close(ready)
if select.select([fd], [], [], limit)[0] and os.read(fd, 1) == b'D':
    sys.exit(0)
try:
    os.killpg(group, signal.SIGTERM)
    time.sleep(.8)
    os.killpg(group, signal.SIGKILL)
except ProcessLookupError:
    pass
sys.exit(124)
"""


def arm(proc, deadline):
    read_end, write_end = os.pipe()
    ready, notify = os.pipe()
    try:
        watcher = subprocess.Popen(
            [sys.executable, "-I", "-c", DEADMAN, str(read_end), str(proc.pid),
             str(int(deadline) + 5), str(notify)],
            start_new_session=True, pass_fds=(read_end, notify), stdin=subprocess.DEVNULL)
        if not select.select([ready], [], [], 4)[0] or os.read(ready, 1) != b'R':
            raise RuntimeError("independent timer did not start")
    except BaseException:
        os.close(write_end)
        terminate_group(proc)
        raise
    finally:
        os.close(read_end)
        os.close(ready)
        os.close(notify)
    return watcher, write_end


def start_guarded(cmd, root, env, deadline):
    # The worker cannot open a listener until the independent timer is ready.
    # If the supervisor exits before that, the pipe closes and exec is skipped.
    read_end, grant = os.pipe()
    gate = ("import os,sys; fd=int(sys.argv[1]); permit=os.read(fd,1); "
            "os.close(fd); os.execv(sys.argv[2],sys.argv[2:]) if permit==b'G' else sys.exit(125)")
    try:
        proc = subprocess.Popen([sys.executable, "-I", "-c", gate, str(read_end), *cmd],
                                cwd=root, env=env, stdin=subprocess.DEVNULL,
                                start_new_session=True, pass_fds=(read_end,))
        watcher, write_end = arm(proc, deadline)
        try:
            os.write(grant, b'G')
        except BaseException:
            os.close(write_end)
            terminate_group(proc)
            raise
    finally:
        os.close(read_end)
        os.close(grant)
    return proc, watcher, write_end


def disarm(watcher, write_end):
    try:
        os.write(write_end, b"D")
    except BrokenPipeError:
        pass
    finally:
        os.close(write_end)
    if watcher.wait(timeout=3):
        raise TimeoutError("independent deadline reached")


def interrupted(_signum, _frame):
    raise InterruptedError("guard interrupted")


def echo(port):
    with socket.socket() as listener:
        listener.settimeout(3)
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        target = listener.getsockname()[1]
        with socket.create_connection(("127.0.0.1", port), timeout=3) as client:
            client.sendall(f"CONNECT 127.0.0.1:{target} HTTP/1.1\r\n\r\n".encode() + b"hello world")
            remote, _ = listener.accept()
            with remote:
                remote.settimeout(3)
                data = b""
                while len(data) < 11:
                    chunk = remote.recv(11)
                    assert chunk
                    data += chunk
                assert data == b"hello world"
                remote.sendall(data)
                line = b""
                while not line.endswith(data):
                    chunk = client.recv(512)
                    assert chunk and len(line) < 1024
                    line += chunk
                assert line.startswith(b"HTTP/1.1 200 ")


def run(args, root, occupied):
    import shutil
    runner = args.runner.resolve()
    app = args.app.resolve() / "Contents/MacOS/AtomHop"
    assert not (args.app / "Contents/Helpers").exists()
    for program in [runner, app.resolve()]:
        assert program.is_file() and Path("/Applications") not in program.parents
    assert not app.is_symlink()
    original = baseline(args.watch_pid)
    with socket.socket() as test:
        test.bind(("127.0.0.1", 0))
        port = test.getsockname()[1]
    env = {"HOME": str(root), "TMPDIR": str(root), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
           "ATOMHOP_DESKTOP_TEST": "1", "LANG": "en_US.UTF-8",
           "SNAPSHOTS": "1" if args.snapshots else "0"}
    if args.hosted_window:
        assert os.getenv("GITHUB_ACTIONS") == "true"
        assert os.getenv("RUNNER_ENVIRONMENT") == "github-hosted"
        assert os.getenv("RUNNER_OS") == "macOS"
        assert Path(os.environ["GITHUB_WORKSPACE"]).resolve() in app.parents
        assert not (Path.home() / "Library/Application Support/AtomHop/State").exists()
        env["ATOMHOP_CHECK_WINDOW"] = "1"
    if args.vendor_package:
        env["CHECK_VENDOR_PACKAGE"] = str(args.vendor_package.resolve())
    for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, interrupted)
    deadline = 70
    cmd = [str(runner), str(app), str(port), str(occupied)]
    proc, watcher, disarm_fd = start_guarded(cmd, root, env, deadline)
    checked = False
    try:
        stop_at = time.monotonic() + deadline
        next_check = time.monotonic() + 1
        while proc.poll() is None:
            if time.monotonic() > stop_at:
                raise TimeoutError("desktop timeout")
            if time.monotonic() >= next_check:
                assert original == baseline(args.watch_pid)
                next_check = time.monotonic() + 1
            if not checked and (root / "ready").is_file():
                # No CLI, provider or supervisor may be running for explicit routing.
                children = subprocess.run(["/usr/bin/pgrep", "-P", str(proc.pid)],
                                          capture_output=True, timeout=3)
                assert children.returncode == 1, "unexpected child in explicit mode"
                assert not (root / "state/control.sock").exists()
                print("Explicit routing has no child process or control socket")
                echo(port)
                checked = True
            time.sleep(.05)
        assert proc.returncode == 0 and checked, proc.returncode
    finally:
        for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT):
            signal.signal(sig, signal.SIG_IGN)
        try:
            terminate_group(proc)
        finally:
            disarm(watcher, disarm_fd)
        assert original == baseline(args.watch_pid)
    with socket.socket() as test:
        test.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        test.bind(("127.0.0.1", port))
    if args.snapshots:
        args.snapshots.mkdir(parents=True, exist_ok=True)
        previews = list(root.glob("*.png"))
        assert {path.stem for path in previews} == {
            "Access", "Welcome", "System", "System-Dark", "Configuration", "Stopped",
            "Agent", "Import", "Inherited", "Configuration-Latency",
            "Configuration-Chinese", "Overwrite-Chinese", "System-Chinese", "Invalid-Draft",
        }
        for path in previews:
            shutil.copyfile(path, args.snapshots / path.name)
    print("Desktop guard passed with unchanged network and closed loopback port")


if __name__ == "__main__":
    assert sys.platform == "darwin" and os.geteuid() != 0 and __debug__
    parser = argparse.ArgumentParser()
    parser.add_argument("runner", type=Path)
    parser.add_argument("app", type=Path)
    parser.add_argument("--watch-pid", action="append", default=[], type=int)
    parser.add_argument("--snapshots", type=Path)
    parser.add_argument("--vendor-package", type=Path)
    parser.add_argument("--hosted-window", action="store_true")
    args = parser.parse_args()
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="ah-ui-", dir="/private/tmp") as root:
        with socket.socket() as occupied:
            occupied.bind(("127.0.0.1", 0))
            occupied.listen(1)
            run(args, Path(root), occupied.getsockname()[1])
