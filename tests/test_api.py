import unittest
from uuid import uuid4
from sqlalchemy import select
from app.api import create_app
from app.models import Event, engine


class TestAPI(unittest.TestCase):
    def setUp(self):
        self.client = create_app().test_client()

    def test_crud(self):
        c = self.client
        self.assertEqual(c.get("/health").status_code, 200)
        name = "Проверка " + uuid4().hex
        created = c.post("/api/tasks", json={"title": name, "description": "текст"})
        self.assertEqual(created.status_code, 201)
        url = created.headers["Location"]
        self.addCleanup(c.delete, url)
        self.assertEqual(c.get(url).json["title"], name)
        changed = c.patch(url, json={"status": "done"})
        self.assertEqual(changed.status_code, 200)
        self.assertEqual(changed.json["description"], "текст")
        args = dict(q=name, status="done", page=1, per_page=1)
        self.assertEqual(c.get("/api/tasks", query_string=args).json["total"], 1)
        self.assertEqual(c.delete(url).status_code, 204)
        self.assertEqual(c.get(url).status_code, 404)
        self.assertEqual(c.get("/api/tasks", query_string=args).json["items"], [])
        from uuid import UUID
        with engine().connect() as conn:
            events = conn.scalars(select(Event.action).where(Event.task_id == UUID(created.json["id"])))
            self.assertCountEqual(events, ["created", "updated", "deleted"])

    def test_invalid(self):
        c = self.client
        self.assertEqual(c.post("/api/tasks", json={"title": " "}).status_code, 422)
        self.assertEqual(c.get("/api/tasks?page=-1").status_code, 422)
        self.assertEqual(c.post("/api/tasks", data="{", content_type="application/json").status_code, 400)
