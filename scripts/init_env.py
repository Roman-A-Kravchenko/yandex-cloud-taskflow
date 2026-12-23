from pathlib import Path
import secrets
import os

path = Path(__file__).resolve().parents[1] / ".env"
try:
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
except FileExistsError:
    print("Existing .env preserved")
else:
    with os.fdopen(fd, "w", encoding="ascii") as stream:
        stream.write("POSTGRES_PASSWORD=" + secrets.token_hex(24) + "\n")
    print("Created local .env")
