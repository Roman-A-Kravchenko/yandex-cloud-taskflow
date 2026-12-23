#!/usr/bin/python3
"""Minute probe (Cloud Functions) and VM memory/disk sampler (systemd)."""
import json
import os
from pathlib import Path
import shutil
import time
from urllib.request import HTTPRedirectHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def call(url, token=None, data=None, metadata=False):
    headers = {"Metadata-Flavor": "Google"} if metadata else {}
    if token:
        headers["Authorization"] = "Bearer " + token
    if data:
        headers["Content-Type"] = "application/json"
    req = Request(url, headers=headers, data=json.dumps(data).encode() if data else None)
    with build_opener(NoRedirect).open(req, timeout=5) as response:
        if response.status != 200:
            raise ValueError("Unexpected HTTP status")
        return json.load(response)


def write(folder, token, labels, samples):
    url = "https://monitoring.api.cloud.yandex.net/monitoring/v2/data/write?service=custom&folderId=" + folder
    metrics = [{"name": "taskflow." + name, "labels": labels, "value": value}
               for name, value in samples.items()]
    result = call(url, token, {"metrics": metrics})
    count = result.get("writtenMetricsCount", result.get("metrics_written", -1))
    if result.get("errorMessage") or int(count) != len(metrics):
        raise RuntimeError("Incomplete metric write")


def healthy_count(response):
    # Each target is counted once, even when both ALB nodes see it as healthy.
    total = 0
    for target in response["targetStates"]:
        zones = target["status"]["zoneStatuses"]
        if not zones:
            raise ValueError("Missing zone status")
        if any(zone["status"] in ("HEALTHY", "PARTIALLY_HEALTHY") for zone in zones):
            total += 1
    return total


def handler(event, context):
    cfg = os.environ
    token = context.token["access_token"]
    started = time.monotonic()
    try:
        ok = call(cfg["HEALTH_URL"]).get("status") == "ok"
    except Exception as error:
        print(json.dumps({"health_error": type(error).__name__}))
        ok = False
    samples = {"up": int(ok), "probe_ms": round((time.monotonic()-started)*1000, 2)}
    url = ("https://alb.api.cloud.yandex.net/apploadbalancer/v1/loadBalancers/"
           + cfg["ALB_ID"] + "/targetStates/" + cfg["BACKEND_ID"] + "/" + cfg["TARGET_ID"])
    try:
        samples["healthy"] = healthy_count(call(url, token))
    except Exception as error:
        # A failed control-plane request is missing data, not zero healthy targets.
        print(json.dumps({"targets_error": type(error).__name__}))
    write(cfg["FOLDER_ID"], token, {"deployment": cfg["DEPLOYMENT"]}, samples)
    if "healthy" not in samples:
        raise RuntimeError("Unavailable target states")
    return samples


def sample_vm():
    cfg = json.loads(Path("/etc/taskflow.json").read_text())
    url = "http://169.254.169.254/computeMetadata/v1/instance/service-accounts/default/token"
    token = call(url, metadata=True)["access_token"]
    mem = {line.split(":")[0]: int(line.split()[1])
           for line in Path("/proc/meminfo").read_text().splitlines()}
    disk = shutil.disk_usage("/")
    write(cfg["folder"], token, {"deployment": cfg["deployment"], "vm": os.uname().nodename},
          {"ram_percent": 100*(1-mem["MemAvailable"]/mem["MemTotal"]),
           "disk_percent": 100*disk.used/disk.total})


if __name__ == "__main__":
    sample_vm()
