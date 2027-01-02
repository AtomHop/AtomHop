"""Zip the single app with reproducible order and executable permissions."""
from hashlib import sha256
from pathlib import Path
import re
import stat
import sys
import zipfile

app = Path(sys.argv[1]).resolve()
version = sys.argv[2]
assert re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-alpha\.[0-9]+)?", version)
output = app.parent / f"AtomHop-v{version}-macos-arm64.zip"
executables = {"Contents/MacOS/AtomHop"}
known = set()
with zipfile.ZipFile(output, "x", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
    for path in sorted(app.rglob("*")):
        assert not path.is_symlink()
        if path.is_dir():
            continue
        assert path.is_file()
        relative = path.relative_to(app).as_posix()
        assert not relative.endswith((".mobileprovision", ".provisionprofile", ".key", ".p12", ".log", ".env"))
        content = path.read_bytes()
        for private in [str(Path.home()), str(Path.cwd()), str(app.parent)]:
            if len(private) > 4:
                assert private.encode() not in content, relative
        assert b"-----BEGIN PRIVATE KEY-----" not in content
        assert "SystemExtensions" not in relative and "PlugIns" not in relative
        assert not relative.startswith("Contents/Helpers/")
        assert not relative.endswith((".a", ".dylib"))
        if relative not in executables:
            assert content[:4] not in {b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"}
        mode = 0o644
        if relative in executables:
            known.add(relative)
            mode = 0o755
        entry = zipfile.ZipInfo("AtomHop.app/" + relative, (2026, 12, 31, 0, 0, 0))
        entry.create_system = 3
        entry.external_attr = (stat.S_IFREG | mode) << 16
        entry.compress_type = zipfile.ZIP_DEFLATED
        archive.writestr(entry, content)
assert known == executables
checksum = f"{sha256(output.read_bytes()).hexdigest()}  {output.name}\n"
output.with_suffix(".zip.sha256").write_text(checksum, encoding="ascii")
print(checksum, end="")
