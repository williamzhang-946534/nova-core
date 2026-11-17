"""SQLite FTS5 full-text index for memory retrieval.

The index is an external-content FTS5 table over ``memories(title, content,
summary, keywords)`` kept in sync with triggers, so structured columns remain
the source of truth and the index can be rebuilt at any time.
"""

import re

from sqlalchemy import text
from sqlalchemy.engine import Connection

MEMORY_FTS_TABLE = "memory_fts"

_FTS_TABLE_DDL = text(
    f"""
    CREATE VIRTUAL TABLE IF NOT EXISTS {MEMORY_FTS_TABLE} USING fts5(
        title,
        content,
        summary,
        keywords,
        content='memories',
        content_rowid='rowid'
    )
    """
)

_TRIGGER_DDLS = (
    text(
        f"""
        CREATE TRIGGER IF NOT EXISTS memories_fts_insert
        AFTER INSERT ON memories BEGIN
            INSERT INTO {MEMORY_FTS_TABLE}(rowid, title, content, summary, keywords)
            VALUES (new.rowid, new.title, new.content, new.summary, new.keywords);
        END
        """
    ),
    text(
        f"""
        CREATE TRIGGER IF NOT EXISTS memories_fts_delete
        AFTER DELETE ON memories BEGIN
            INSERT INTO {MEMORY_FTS_TABLE}(memory_fts, rowid, title, content, summary, keywords)
            VALUES ('delete', old.rowid, old.title, old.content, old.summary, old.keywords);
        END
        """
    ),
    text(
        f"""
        CREATE TRIGGER IF NOT EXISTS memories_fts_update
        AFTER UPDATE OF title, content, summary, keywords ON memories BEGIN
            INSERT INTO {MEMORY_FTS_TABLE}(memory_fts, rowid, title, content, summary, keywords)
            VALUES ('delete', old.rowid, old.title, old.content, old.summary, old.keywords);
            INSERT INTO {MEMORY_FTS_TABLE}(rowid, title, content, summary, keywords)
            VALUES (new.rowid, new.title, new.content, new.summary, new.keywords);
        END
        """
    ),
)

_REBUILD_DDL = text(f"INSERT INTO {MEMORY_FTS_TABLE}({MEMORY_FTS_TABLE}) VALUES ('rebuild')")


def ensure_memory_fts(connection: Connection) -> None:
    """Create the index and triggers when missing, then rebuild deterministically."""

    connection.execute(_FTS_TABLE_DDL)
    for ddl in _TRIGGER_DDLS:
        connection.execute(ddl)
    connection.execute(_REBUILD_DDL)


def drop_memory_fts(connection: Connection) -> None:
    """Remove triggers and the index; the memories table is untouched."""

    for trigger_name in ("memories_fts_insert", "memories_fts_delete", "memories_fts_update"):
        connection.execute(text(f"DROP TRIGGER IF EXISTS {trigger_name}"))
    connection.execute(text(f"DROP TABLE IF EXISTS {MEMORY_FTS_TABLE}"))


def build_fts_match_expression(query: str, *, operator: str) -> str:
    """Convert free text into a safe FTS5 MATCH expression.

    Every whitespace-separated term becomes a quoted phrase token; embedded
    double quotes are doubled so user input cannot change MATCH syntax.
    """

    terms = [term for term in re.split(r"\s+", query.strip()) if term]
    if not terms:
        return ""
    quoted = ['"' + term.replace('"', '""') + '"' for term in terms]
    return f" {operator} ".join(quoted)
