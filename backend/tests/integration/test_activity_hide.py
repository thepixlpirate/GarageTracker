"""Removing items from your own activity list."""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import delete

from app.models.garagetracker import ActivityHidden, DriveSummary


@pytest.mark.asyncio
async def test_removed_items_leave_only_your_list(client, auth_headers, db_session, test_user):
    start = datetime.now(UTC) - timedelta(hours=1)
    try:
        made = await client.post(
            "/api/driving/trips",
            json={
                "client_id": "hide-me",
                "started_at": start.isoformat(),
                "ended_at": (start + timedelta(minutes=20)).isoformat(),
                "distance_km": 12,
                "score": 88,
            },
            headers=auth_headers,
        )
        assert made.status_code == 200, made.text
        items = (await client.get("/api/activity", headers=auth_headers)).json()
        drive = next(i for i in items if i["category"] == "drives")

        hidden = await client.post(
            "/api/activity/hide", json={"ids": [drive["id"]]}, headers=auth_headers
        )
        assert hidden.status_code == 204, hidden.text
        after = (await client.get("/api/activity", headers=auth_headers)).json()
        assert drive["id"] not in [i["id"] for i in after]
        # The drive itself is still there.
        report = (await client.get("/api/driving/report", headers=auth_headers)).json()
        assert report["drives"] >= 1
    finally:
        await db_session.execute(
            delete(ActivityHidden).where(ActivityHidden.user_id == test_user["id"])
        )
        await db_session.execute(
            delete(DriveSummary).where(DriveSummary.user_id == test_user["id"])
        )
        await db_session.commit()
