"""Entrypoint used on private Cloud VMs."""
import json
import os
from pathlib import Path
import subprocess
import sys

role = sys.argv[1]
values = json.loads(Path("/run/taskflow.json").read_text())
os.environ.update(values)
if role == "api":
    subprocess.run(["alembic", "upgrade", "head"], check=True)
    os.execlp("gunicorn", "gunicorn", "-w", "2", "-b", "0.0.0.0:8080", "wsgi:app")
elif role == "worker":
    os.execlp("python", "python", "worker.py")
else:
    sys.exit(2)
