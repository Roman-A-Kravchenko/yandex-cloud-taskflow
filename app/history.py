import os
from concurrent.futures import ThreadPoolExecutor
from functools import partial

from flask import request, current_app
from sqlalchemy import select, func
from app.domain import pagination
from app.models import Event
from history_writer.index import client, read_event


def register(app, sessions):
    @app.get("/api/history")
    @app.get("/api/tasks/<uuid:task_id>/history")
    def history(task_id=None):
        page, size = pagination(request.args)
        size = min(size, 10)
        stmt = select(Event.task_id, Event.id)
        if task_id is not None:
            stmt = stmt.where(Event.task_id == task_id)
        with sessions() as db:
            total = db.scalar(select(func.count()).select_from(stmt.subquery()))
            ids = db.execute(stmt.order_by(Event.created_at.desc(), Event.id.desc())
                             .offset((page-1)*size).limit(size)).all()
        try:
            fetch = partial(read_event, client("s3"), os.environ["HISTORY_BUCKET"])
            with ThreadPoolExecutor(max_workers=5) as pool:
                results = list(pool.map(fetch, ids))
        except Exception as exc:
            current_app.logger.error('{"history_error":"%s"}', type(exc).__name__)
            return {"error": "Хранилище истории временно недоступно"}, 503
        return dict(total=total, page=page, per_page=size, pending=results.count(None),
                    items=[item for item in results if item is not None])
