from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo

root = Path(__file__).resolve().parents[1]
output = root / "history-writer.zip"
with ZipFile(output, "w") as archive:
    for name in ("index.py", "requirements.txt"):
        info = ZipInfo(name)
        info.external_attr = 0o100644 << 16
        archive.writestr(info, (root / "history_writer" / name).read_bytes(), ZIP_DEFLATED)
print(output)

output = root / "probe.zip"
with ZipFile(output, "w") as archive:
    info = ZipInfo("probe.py")
    info.external_attr = 0o100644 << 16
    archive.writestr(info, (root / "monitoring" / "probe.py").read_bytes(), ZIP_DEFLATED)
print(output)
