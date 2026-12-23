from datetime import date
import re

STATUSES = ("new", "in_progress", "done")


class Invalid(ValueError):
    pass


def validate(data, *, partial=False):
    if not isinstance(data, dict) or not data:
        raise Invalid("Ожидается непустой объект JSON")
    extra = set(data) - {"title", "description", "status", "due_date"}
    if extra:
        raise Invalid("Неизвестные поля: " + ", ".join(sorted(extra)))
    values = {} if partial else dict(description="", status="new", due_date=None)
    values.update(data)
    if not partial or "title" in values:
        title = values.get("title")
        if not isinstance(title, str) or not 1 <= len(title.strip()) <= 200:
            raise Invalid("Название должно содержать от 1 до 200 символов")
        values["title"] = title.strip()
    if "description" in values:
        desc = values["description"]
        if not isinstance(desc, str) or len(desc) > 5000:
            raise Invalid("Описание должно быть строкой до 5000 символов")
    if any(isinstance(v, str) and "\x00" in v for v in values.values()):
        raise Invalid("Недопустимый нулевой символ")
    if "status" in values and values["status"] not in STATUSES:
        raise Invalid("Статус должен быть new, in_progress или done")
    due = values.get("due_date")
    if due is not None:
        if not isinstance(due, str) or not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", due):
            raise Invalid("Формат срока — ГГГГ-ММ-ДД")
        try:
            values["due_date"] = date.fromisoformat(due)
        except ValueError:
            raise Invalid("Такой даты нет в календаре") from None
    return values


def pagination(args):
    try:
        page, size = int(args.get("page", 1)), int(args.get("per_page", 20))
        if 1 <= page <= 1000000 and 1 <= size <= 100:
            return page, size
    except (ValueError, TypeError):
        pass
    raise Invalid("page от 1 до 1000000, per_page от 1 до 100")
