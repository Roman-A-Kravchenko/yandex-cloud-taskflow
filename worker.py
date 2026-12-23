"""Outbox publisher. Only the local emulator also needs a consumer."""
import json
import os
import time

from sqlalchemy import select, update
from sqlalchemy.orm import sessionmaker

from app.models import engine, Event, utcnow
from history_writer.index import client, handler, publish


def send_one(sessions, queue, url):
    with sessions.begin() as db:
        row = db.scalar(select(Event).where(Event.sent_at.is_(None))
                        .order_by(Event.created_at, Event.id).limit(1)
                        .with_for_update(skip_locked=True))
        if row is None:
            return False
        publish(queue, url, row)
        row.sent_at = utcnow()
    return True


def bootstrap_local(sessions, queue):
    storage = client("s3")
    bucket = os.environ["HISTORY_BUCKET"]
    url = queue.create_queue(QueueName="taskflow-events",
                             Attributes={"VisibilityTimeout": "15"})["QueueUrl"]
    if bucket not in [b["Name"] for b in storage.list_buckets()["Buckets"]]:
        with sessions.begin() as db:
            db.execute(update(Event).values(sent_at=None))
        storage.create_bucket(Bucket=bucket)
    return url


def consume_local(queue, url):
    batch = queue.receive_message(QueueUrl=url, MaxNumberOfMessages=10)
    for record in batch.get("Messages", []):
        handler({"messages": [{"details": {"message": {"body": record["Body"]}}}]}, None)
        queue.delete_message(QueueUrl=url, ReceiptHandle=record["ReceiptHandle"])


def main():
    sessions = sessionmaker(engine())
    local = os.getenv("TASKFLOW_EMULATOR") == "1"
    queue = client("sqs")
    url = None if local else os.environ["QUEUE_URL"]
    delay = 1
    while True:
        try:
            if not local and not url.startswith("https://"):
                url = queue.get_queue_url(QueueName=os.environ["QUEUE_NAME"])["QueueUrl"]
            if local and not url:
                url = bootstrap_local(sessions, queue)
            sent = send_one(sessions, queue, url)
            if local:
                consume_local(queue, url)
            delay = 1
            if not sent:
                time.sleep(1)
        except Exception as error:
            print(json.dumps({"worker_error": type(error).__name__, "retry_seconds": delay}),
                  flush=True)
            if local:
                url = None
            time.sleep(delay)
            delay = min(delay * 2, 30)


if __name__ == "__main__":
    main()
