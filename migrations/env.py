from alembic import context
from sqlalchemy import text
from app.models import Base, engine

with engine().begin() as connection:
    connection.execute(text("SELECT pg_advisory_xact_lock(81237021)"))
    context.configure(connection=connection, target_metadata=Base.metadata)
    with context.begin_transaction():
        context.run_migrations()
