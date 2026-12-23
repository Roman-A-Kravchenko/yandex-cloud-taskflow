"""Exercise a dedicated task on the local demo or an explicitly selected ALB."""
import os
import json
import time
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from uuid import uuid4


def call(path, method="GET", body=None):
    base = os.environ.get("TASKFLOW_URL", "http://127.0.0.1:8080").rstrip("/")
    req = Request(base + "/api/" + path,
                  data=json.dumps(body).encode() if body else None, method=method,
                  headers={"Content-Type": "application/json"})
    with urlopen(req, timeout=15) as result:
        if result.status != 204:
            return json.load(result)


task = call("tasks", "POST", {"title": "History test " + uuid4().hex})
path = "tasks/" + task["id"]
try:
    call(path, "PATCH", {"status": "done"})
finally:
    call(path, "DELETE")
for _ in range(30):
    try:
        result = call(path + "/history")
    except HTTPError as error:
        if error.code != 503:
            raise
        time.sleep(2)
        continue
    if result["pending"] == 0 and result["total"] == 3:
        events = {item["action"]: item for item in result["items"]}
        if set(events) != {"created", "updated", "deleted"}:
            raise RuntimeError("Event missing")
        change = events["updated"]["payload"]
        if change["before"]["status"] != "new" or change["after"]["status"] != "done":
            raise RuntimeError("Invalid change")
        print("PASS", task["id"], "created, updated, deleted")
        break
    time.sleep(2)
else:
    raise TimeoutError("History incomplete for " + task["id"])
