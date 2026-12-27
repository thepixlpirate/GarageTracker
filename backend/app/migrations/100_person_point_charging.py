"""GarageTracker: remember whether a phone was charging with each spot it sent.

Adds ``gt_person_points.charging`` (nullable: older points and trackers that
don't say stay unknown).

FATAL: the PersonPoint model maps this column.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text

FATAL = True

_COLUMNS: tuple[tuple[str, str], ...] = (("charging", "BOOLEAN"),)


def _get_fallback_engine():
    db_path = os.environ.get("DATABASE_PATH")
    if db_path:
        return create_engine(f"sqlite:///{db_path}")
    data_dir = Path(os.getenv("DATA_DIR", "/data"))
    return create_engine(f"sqlite:///{data_dir / 'mygarage.db'}")


def upgrade(engine: Engine | None = None) -> None:
    if engine is None:
        # Run standalone: it builds its own engine, so it closes it too.
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    inspector = inspect(engine)
    if not inspector.has_table("gt_person_points"):
        return

    existing = {c["name"] for c in inspector.get_columns("gt_person_points")}
    missing = [(name, ddl) for name, ddl in _COLUMNS if name not in existing]
    if not missing:
        print("✓ gt_person_points.charging already present")
        return

    with engine.begin() as conn:
        for name, ddl in missing:
            conn.execute(text(f"ALTER TABLE gt_person_points ADD COLUMN {name} {ddl}"))
            print(f"✓ Added gt_person_points.{name}")


def downgrade():  # pragma: no cover
    raise NotImplementedError("Migration 100 is forward-only.")


if __name__ == "__main__":
    upgrade()
