"""Pack the verified static link inputs and signed installer for Homebrew."""
import gzip
import hashlib
import io
from pathlib import Path
import re
import sys
import tarfile


def package(core, destination):
    required = {"libatomhop_core.a", "AtomHop.h", "SHA256SUMS", "VERSION", "LICENSE", "THIRD-PARTY.md", "ProxyBridge.pkg"}
    if core.is_symlink() or {item.name for item in core.iterdir()} != required | {"licenses"}:
        raise ValueError("Unexpected engine directory layout")
    files = []
    for path in sorted(core.rglob("*")):
        name = path.relative_to(core)
        if path.is_symlink():
            raise ValueError("Symlinks are not allowed")
        if path.is_dir() and name.parts[0] == "licenses":
            continue
        if not path.is_file() or path.stat().st_mode & 0o111:
            raise ValueError("Unexpected file type or executable")
        if name.as_posix() not in required and not (
            name.parts[0] == "licenses" and len(name.parts) >= 2
            and re.match(r"(?i)^(licen[sc]e|notice|copying|copyright|rust-library)", name.name)
        ):
            raise ValueError("Unexpected archive entry")
        files.append((path, name.as_posix()))
    if len(files) <= len(required):
        raise ValueError("Missing engine notices")

    version = (core / "VERSION").read_text().strip()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-alpha\.[0-9]+)?", version):
        raise ValueError("Invalid engine version")
    if hashlib.sha256((core / "ProxyBridge.pkg").read_bytes()).hexdigest() != (
        "acc5c06c8a06ebe8d7ef99d3472bc0dbc2e15e7651c7a1191de81af668e457d2"
    ):
        raise ValueError("Unexpected provider installer")
    checks = "".join(
        hashlib.sha256((core / name).read_bytes()).hexdigest() + "  " + name + "\n"
        for name in ("libatomhop_core.a", "AtomHop.h", "VERSION")
    )
    if (core / "SHA256SUMS").read_text() != checks:
        raise ValueError("Engine checksums do not match")

    destination.mkdir(parents=True, exist_ok=True)
    archive = destination / f"atomhop-core-v{version}-macos-arm64.tar.gz"
    with archive.open("xb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw, mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            for path, name in files:
                data = path.read_bytes()
                if name == "libatomhop_core.a" and not data.startswith(b"!<arch>\n"):
                    raise ValueError("Expected a static archive")
                info = tarfile.TarInfo("core/" + name)
                info.size = len(data)
                info.mode = 0o644
                tar.addfile(info, io.BytesIO(data))
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest() + "  " + archive.name + "\n"
    archive.with_name(archive.name + ".sha256").write_text(checksum, encoding="ascii")
    print(checksum, end="")


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]))
