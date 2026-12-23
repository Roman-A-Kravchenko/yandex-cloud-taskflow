"""Tasks and transactional outbox."""
from alembic import op

revision = "001"
down_revision = None


def upgrade():
    op.execute("""CREATE TABLE tasks (
      id uuid PRIMARY KEY, title varchar(200) NOT NULL,
      description text NOT NULL, status varchar(16) NOT NULL
      CHECK (status IN ('new','in_progress','done')), due_date date,
      created_at timestamptz NOT NULL, updated_at timestamptz NOT NULL
    )""")
    op.execute("CREATE INDEX tasks_order ON tasks (created_at DESC, id DESC)")
    op.execute("""CREATE TABLE outbox_events (
      id uuid PRIMARY KEY, task_id uuid NOT NULL, action varchar(16) NOT NULL,
      payload jsonb NOT NULL, created_at timestamptz NOT NULL, sent_at timestamptz
    )""")
    op.execute("CREATE INDEX pending ON outbox_events (created_at) WHERE sent_at IS NULL")


def downgrade():
    op.drop_table("outbox_events")
    op.drop_table("tasks")
