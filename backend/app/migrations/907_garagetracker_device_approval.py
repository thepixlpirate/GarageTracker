"""GarageTracker: new phones can wait for approval.

Adds to gt_app_devices: approved (BOOLEAN, default TRUE, so every phone that
is already signed in stays signed in).

FATAL: the mapped model selects this column.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text

FATAL = True

_COLUMNS = {
    "gt_app_devices": {
        "approved": "BOOLEAN NOT NULL DEFAULT TRUE",
    },
}


def _get_fallback_engine() -> Engine:
    """Build a SQLite engine from environment for standalone execution."""
    db_path = os.environ.get("DATABASE_PATH")
    if db_path:
        return create_engine(f"sqlite:///{db_path}")
    data_dir = Path(os.getenv("DATA_DIR", "/data"))
    return create_engine(f"sqlite:///{data_dir / 'mygarage.db'}")


def upgrade(engine: Engine | None = None) -> None:
    """Add each column that is absent."""
    if engine is None:
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    inspector = inspect(engine)
    for table, columns in _COLUMNS.items():
        if not inspector.has_table(table):
            continue
        have = {c["name"] for c in inspector.get_columns(table)}
        with engine.begin() as conn:
            for name, kind in columns.items():
                if name not in have:
                    conn.execute(text(f"ALTER TABLE {table} ADD COLUMN {name} {kind}"))


def downgrade() -> None:  # pragma: no cover
    """Forward-only."""
    raise NotImplementedError("Migration 907 is forward-only.")


if __name__ == "__main__":
    upgrade()
