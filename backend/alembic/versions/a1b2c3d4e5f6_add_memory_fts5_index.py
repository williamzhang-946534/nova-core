"""add memory FTS5 retrieval index

Revision ID: a1b2c3d4e5f6
Revises: 9c0d1e2f3a4b
Create Date: 2026-11-17
"""

from collections.abc import Sequence

from alembic import op
from arvuno_core.persistence.memory_fts import drop_memory_fts, ensure_memory_fts

revision: str = "a1b2c3d4e5f6"
down_revision: str | None = "9c0d1e2f3a4b"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    ensure_memory_fts(op.get_bind())


def downgrade() -> None:
    drop_memory_fts(op.get_bind())
