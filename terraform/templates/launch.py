#!/usr/bin/python3
"""Root-only systemd launcher. Secrets live in /run and never enter Docker metadata."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import quote
from urllib.request import Request, urlopen

ROOT = Path("/run/taskflow")
META = "http://169.254.169.254/computeMetadata/v1/instance/"


def request(url, headers):
    with urlopen(Request(url, headers=headers), timeout=15) as response:
        return response.read()


def metadata(field):
    return request(META + field, {"Metadata-Flavor": "Google"}).decode().strip()


def secret(identifier, token):
    url = "https://payload.lockbox.api.cloud.yandex.net/lockbox/v1/secrets/" + identifier
    payload = json.loads(request(url + "/payload", {"Authorization": "Bearer " + token}))
    return {entry["key"]: entry["textValue"] for entry in payload["entries"]}


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def setup(config, token):
    if not shutil.which("docker"):
        for path in [Path("/etc/apt/sources.list"), *Path("/etc/apt/sources.list.d").glob("*.sources"),
                     *Path("/etc/apt/sources.list.d").glob("*.list")]:
            if path.exists():
                path.write_text(path.read_text().replace("http://", "https://"))
        os.environ["DEBIAN_FRONTEND"] = "noninteractive"
        run("apt-get", "-o", "Acquire::Retries=3", "update")
        run("apt-get", "install", "-y", "docker.io")
    run("systemctl", "enable", "--now", "docker")
    ca = ROOT / "root.crt"
    ca.write_bytes(request("https://storage.yandexcloud.net/cloud-certs/RootCA.pem", {}))
    ca.chmod(0o444)
    with tempfile.TemporaryDirectory(dir=ROOT) as temp:
        run("docker", "--config", temp, "login", "--username", "iam", "--password-stdin",
            "registry.yandexcloud.net", input=token.encode())
        run("docker", "--config", temp, "pull", config["image"])


def start(role, config, token):
    password = quote(secret(config["database"], token)["password"], safe="")
    auth = secret(config[role], token)
    values = {k: auth[k] for k in ("AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY")}
    values["DATABASE_URL"] = ("postgresql+psycopg://taskflow:" + password + "@" + config["host"]
                              + ":6432/taskflow?sslmode=verify-full&sslrootcert=/run/root.crt")
    values["INSTANCE_ID"] = metadata("id")
    values["APP_VERSION"] = config["image"].split("@")[-1]
    if role == "api":
        values.update(HISTORY_BUCKET=config["bucket"], STATIC_BASE_URL=config["static_url"])
    else:
        values.update(QUEUE_URL=config["queue"], QUEUE_NAME=config["queue_name"])
    path = ROOT / (role + ".json")
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(values))
    temporary.chmod(0o444)
    temporary.replace(path)
    name = "taskflow-" + role
    subprocess.run(["docker", "rm", "-f", name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    args = ["docker", "run", "--rm", "--name", name, "--cap-drop=ALL", "--security-opt=no-new-privileges",
            "-v", str(path) + ":/run/taskflow.json:ro", "-v", str(ROOT / "root.crt") + ":/run/root.crt:ro"]
    if role == "api":
        args += ["-p", "8080:8080"]
    os.execvp("docker", args + [config["image"], "python", "container_start.py", role])


if __name__ == "__main__":
    os.umask(0o077)
    ROOT.mkdir(mode=0o700, exist_ok=True)
    config = json.loads(Path("/etc/taskflow.json").read_text())
    token = json.loads(metadata("service-accounts/default/token"))["access_token"]
    role = sys.argv[1]
    if role == "setup":
        setup(config, token)
    elif role in ("api", "worker"):
        start(role, config, token)
    else:
        sys.exit(2)
