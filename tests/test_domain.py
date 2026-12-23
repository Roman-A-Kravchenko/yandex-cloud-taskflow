import unittest
from datetime import date
from app.domain import validate, pagination, Invalid


class TaskValidation(unittest.TestCase):
    def test_create(self):
        self.assertEqual(validate({"title": "  Задача "}),
                         dict(title="Задача", status="new", description="", due_date=None))

    def test_partial(self):
        self.assertEqual(validate({"status": "done"}, partial=True), {"status": "done"})

    def test_date(self):
        self.assertEqual(validate({"due_date": "2028-02-29"}, partial=True),
                         {"due_date": date(2028, 2, 29)})

    def test_clear_date(self):
        self.assertEqual(validate({"due_date": None}, partial=True), {"due_date": None})

    def test_invalid(self):
        for item in ({}, [], None, {"status": "done"}, {"title": " "},
                     {"title": "x"*201}, {"title": "x", "id": 8},
                     {"title": "x", "description": "d"*5001},
                     {"title": "x", "status": "invalid"},
                     {"title": "x", "due_date": "2025-02-29"},
                     {"title": "x", "due_date": "20251223"}):
            with self.subTest(item=str(item)[:30]), self.assertRaises(Invalid):
                validate(item)

    def test_pages(self):
        self.assertEqual(pagination({}), (1, 20))
        self.assertEqual(pagination({"page": "2", "per_page": "100"}), (2, 100))

    def test_bad_pages(self):
        for item in ({"page": "0"}, {"page": "-2"}, {"per_page": "101"}, {"page": "xx"}):
            with self.assertRaises(Invalid):
                pagination(item)
