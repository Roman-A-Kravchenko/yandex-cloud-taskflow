import json
import os
import socket
import time
from uuid import uuid4

from flask import Flask, request, g, render_template
from sqlalchemy import select, func
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import sessionmaker
from werkzeug.exceptions import HTTPException, NotFound

from app.domain import validate, pagination, Invalid, STATUSES
from app.models import Task, Event, utcnow, engine
from app.history import register


def create_app():
    assets = os.getenv("STATIC_BASE_URL", "").rstrip("/")
    app = Flask(__name__, static_folder=None if assets else "../static", static_url_path="/static")

    @app.get("/")
    def index():
        return render_template("index.html", assets=assets or "/static")
    app.config["MAX_CONTENT_LENGTH"] = 65536
    sessions = sessionmaker(engine())
    register(app, sessions)
    instance = os.getenv("INSTANCE_ID", socket.gethostname())

    @app.before_request
    def start():
        g.start = time.monotonic()
        g.rid = str(uuid4())

    @app.after_request
    def log(response):
        response.headers["X-Request-ID"] = g.rid
        print(json.dumps(dict(time=utcnow().isoformat(), request_id=g.rid,
                              route=str(request.url_rule), method=request.method,
                              status=response.status_code, instance=instance,
                              ms=round((time.monotonic()-g.start)*1000, 2))), flush=True)
        return response

    @app.errorhandler(Exception)
    def error(exc):
        if isinstance(exc, Invalid):
            return {"error": str(exc)}, 422
        if isinstance(exc, HTTPException):
            response = exc.get_response()
            response.data = app.json.dumps({"error": exc.description})
            response.content_type = "application/json"
            return response
        print(json.dumps(dict(request_id=g.rid, exception=type(exc).__name__)), flush=True)
        if isinstance(exc, SQLAlchemyError):
            return {"error": "Ошибка обращения к базе данных"}, 503
        return {"error": "Внутренняя ошибка сервера"}, 500

    @app.get("/health")
    def health():
        with sessions() as db:
            db.execute(select(Task.id).limit(1))
            db.execute(select(Event.id).limit(1))
        return {"status": "ok"}

    @app.get("/api/version")
    def version():
        return {"version": os.getenv("APP_VERSION", "0.3.0"), "instance": instance}

    @app.get("/api/tasks")
    def tasks():
        page, size = pagination(request.args)
        stmt = select(Task)
        status = request.args.get("status")
        if status is not None:
            if status not in STATUSES:
                raise Invalid("Неизвестный статус")
            stmt = stmt.where(Task.status == status)
        query = request.args.get("q", "").strip()
        if query:
            stmt = stmt.where(Task.title.icontains(query, autoescape=True))
        with sessions() as db:
            total = db.scalar(select(func.count()).select_from(stmt.subquery()))
            rows = db.scalars(stmt.order_by(Task.created_at.desc(), Task.id.desc())
                              .limit(size).offset((page-1)*size))
            return dict(items=[row.json() for row in rows], total=total,
                        page=page, per_page=size)

    @app.get("/api/statistics")
    def statistics():
        with sessions() as db:
            counts = dict(db.execute(select(Task.status, func.count()).group_by(Task.status)).all())
        return dict(total=sum(counts.values()), **{key: counts.get(key, 0) for key in STATUSES})

    @app.post("/api/tasks")
    def create():
        task = Task(**validate(request.get_json()))
        with sessions.begin() as db:
            db.add(task)
            db.flush()
            result = task.json()
            db.add(Event(task_id=task.id, action="created", payload={"after": result}))
        return result, 201, {"Location": "/api/tasks/" + result["id"]}

    @app.route("/api/tasks/<uuid:task_id>", methods=["GET", "PATCH", "DELETE"])
    def detail(task_id):
        changes = validate(request.get_json(), partial=True) if request.method == "PATCH" else {}
        with sessions.begin() as db:
            task = db.get(Task, task_id, with_for_update=request.method in ("PATCH", "DELETE"))
            if task is None:
                raise NotFound("Задача не найдена")
            before = task.json()
            if request.method == "DELETE":
                db.add(Event(task_id=task_id, action="deleted", payload={"before": before}))
                db.delete(task)
                return "", 204
            if changes:
                for key, value in changes.items():
                    setattr(task, key, value)
                task.updated_at = utcnow()
                db.add(Event(task_id=task_id, action="updated",
                             payload={"before": before, "after": task.json()}))
            return task.json()

    return app
