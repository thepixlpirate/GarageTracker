"""GarageTracker: put people who are in no group into the family's groups.

People invited before invites joined the inviter's groups ended up in no group
at all. Once any group exists the map only shows people who share a group, so
nobody could see them and they could see nobody.

Once, for every active person in no group: add them to each permanent group an
admin made (or every permanent group, if no admin made one). Runs a single
time, so taking someone out of every group later stays that way.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text

FATAL = False


def _get_fallback_engine() -> Engine:
    """Build a SQLite engine from environment for standalone execution."""
    db_path = os.environ.get("DATABASE_PATH")
    if db_path:
        return create_engine(f"sqlite:///{db_path}")
    data_dir = Path(os.getenv("DATA_DIR", "/data"))
    return create_engine(f"sqlite:///{data_dir / 'mygarage.db'}")


def upgrade(engine: Engine | None = None) -> None:
    if engine is None:
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    inspector = inspect(engine)
    if not (inspector.has_table("gt_circles") and inspector.has_table("gt_circle_members")):
        return
    with engine.begin() as conn:
        groups = [
            row[0]
            for row in conn.execute(
                text(
                    "SELECT c.id FROM gt_circles c JOIN users u ON u.id = c.created_by "
                    "WHERE c.ends_at IS NULL AND u.is_admin = :yes"
                ),
                {"yes": True},
            )
        ]
        if not groups:
            groups = [
                row[0]
                for row in conn.execute(text("SELECT id FROM gt_circles WHERE ends_at IS NULL"))
            ]
        if not groups:
            return
        lonely = [
            row[0]
            for row in conn.execute(
                text(
                    "SELECT id FROM users WHERE is_active = :yes "
                    "AND id NOT IN (SELECT user_id FROM gt_circle_members)"
                ),
                {"yes": True},
            )
        ]
        for user_id in lonely:
            for circle_id in groups:
                conn.execute(
                    text(
                        "INSERT INTO gt_circle_members (circle_id, user_id) "
                        "VALUES (:circle, :user)"
                    ),
                    {"circle": circle_id, "user": user_id},
                )
