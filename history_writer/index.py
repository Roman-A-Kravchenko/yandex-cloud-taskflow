"""Deploy this directory as a zip with index.handler at its root."""
import json
import os
from datetime import datetime
from functools import lru_cache
from uuid import UUID


@lru_cache
def client(service):
    import boto3
    from botocore.config import Config
    endpoints = {"s3": "https://storage.yandexcloud.net",
                 "sqs": "https://message-queue.api.cloud.yandex.net"}
    local = os.environ.get("TASKFLOW_EMULATOR") == "1"
    return boto3.client(service, region_name="us-east-1" if local else "ru-central1",
                        endpoint_url="http://emulator:5000" if local else endpoints[service],
                        config=Config(connect_timeout=2, read_timeout=4,
                                      retries={"total_max_attempts": 2},
                                      s3={"addressing_style": "path"}))


def key(task_id, event_id):
    return f"events/{UUID(str(task_id))}/{UUID(str(event_id))}.json"


def encode(event):
    return json.dumps(event, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def publish(queue, url, row):
    body = encode(dict(version=1, event_id=str(row.id), task_id=str(row.task_id),
                       action=row.action, created_at=row.created_at.isoformat(),
                       payload=row.payload))
    return queue.send_message(QueueUrl=url, MessageBody=body)["MessageId"]


def validate(item):
    fields = {"created": ["after"], "updated": ["before", "after"], "deleted": ["before"]}
    if item["version"] != 1 or item["action"] not in fields:
        raise ValueError("Invalid event")
    if not datetime.fromisoformat(item["created_at"]).tzinfo:
        raise ValueError("Missing timezone")
    for field in fields[item["action"]]:
        if item["payload"][field]["id"] != item["task_id"]:
            raise ValueError("Task mismatch")
    return key(item["task_id"], item["event_id"])


def process(event, storage, bucket):
    messages = event["messages"]
    if not messages:
        raise ValueError("Empty batch")
    for envelope in messages:
        item = json.loads(envelope["details"]["message"]["body"])
        storage.put_object(Bucket=bucket, Key=validate(item),
                           Body=encode(item).encode(), ContentType="application/json")
    return {"written": len(messages)}


def handler(event, context):
    return process(event, client("s3"), os.environ["HISTORY_BUCKET"])


def read_event(storage, bucket, ids):
    path = key(*ids)
    try:
        stream = storage.get_object(Bucket=bucket, Key=path)["Body"]
    except storage.exceptions.NoSuchKey:
        return None
    try:
        item = json.loads(stream.read())
    finally:
        stream.close()
    if validate(item) != path:
        raise ValueError("History object mismatch")
    return item
