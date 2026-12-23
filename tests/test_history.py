import io
import json
import unittest
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4

from history_writer.index import handler, publish, read_event, key


class Bucket(dict):
    exceptions = SimpleNamespace(NoSuchKey=KeyError)

    def put_object(self, **args):
        self[args["Key"]] = args

    def get_object(self, Bucket, Key):
        return {"Body": io.BytesIO(self[Key]["Body"])}


class Pipeline(unittest.TestCase):
    def setUp(self):
        self.storage = Bucket()
        self.task = uuid4()
        self.row = SimpleNamespace(id=uuid4(), task_id=self.task, action="created",
                                   created_at=datetime.now(timezone.utc),
                                   payload={"after": {"id": str(self.task), "title": "Проверка"}})
        self.messages = []

    def send_message(self, QueueUrl, MessageBody):
        self.messages.append({"details": {"message": {"body": MessageBody}}})
        return {"MessageId": "ok"}

    def invoke(self):
        with patch("history_writer.index.client", return_value=self.storage), \
                patch.dict("os.environ", HISTORY_BUCKET="private"):
            return handler({"messages": self.messages}, None)

    def test_roundtrip_duplicate(self):
        ids = (self.task, self.row.id)
        self.assertIsNone(read_event(self.storage, "private", ids))
        self.assertEqual(publish(self, "url", self.row), "ok")
        self.invoke()
        self.invoke()
        self.assertEqual(len(self.storage), 1)
        obj = self.storage[key(*ids)]
        self.assertEqual(obj["Bucket"], "private")
        self.assertEqual(obj["ContentType"], "application/json")
        self.assertEqual(read_event(self.storage, "private", ids)["payload"], self.row.payload)

    def test_batch(self):
        publish(self, "url", self.row)
        self.row.id = uuid4()
        self.row.action = "deleted"
        self.row.payload = {"before": self.row.payload["after"]}
        publish(self, "url", self.row)
        self.assertEqual(self.invoke()["written"], 2)
        self.assertEqual(len(self.storage), 2)

    def test_failed_write_is_retried(self):
        publish(self, "url", self.row)
        with patch.object(self.storage, "put_object", side_effect=TimeoutError):
            with self.assertRaises(TimeoutError):
                self.invoke()
        self.invoke()
        self.assertEqual(len(self.storage), 1)

    def test_bad_event(self):
        self.row.payload["after"]["id"] = str(uuid4())
        publish(self, "url", self.row)
        with self.assertRaises(ValueError):
            self.invoke()
        self.assertFalse(self.storage)

    def test_path(self):
        with self.assertRaises(ValueError):
            key("../../invalid", uuid4())

    def test_invalid_json(self):
        self.messages.append({"details": {"message": {"body": "bad"}}})
        with self.assertRaises(json.JSONDecodeError):
            self.invoke()
