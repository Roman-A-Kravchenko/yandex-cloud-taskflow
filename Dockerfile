FROM python:3.12-slim
WORKDIR /srv
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && useradd --create-home taskflow
COPY app/ app/
COPY static/ static/
COPY migrations/ migrations/
COPY tests/ tests/
COPY alembic.ini wsgi.py ./
USER taskflow
EXPOSE 8080
CMD ["gunicorn", "--workers", "2", "--bind", "0.0.0.0:8080", "wsgi:app"]
