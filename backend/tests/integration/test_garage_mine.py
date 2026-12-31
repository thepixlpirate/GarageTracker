"""`/api/dashboard?mine=true`: the GarageTracker app and garage page.

Everyone, admins included, sees just their own vehicles plus the ones someone
shared with them. A family member's private vehicle stays off the admin's
garage until it's shared, the same as in the app.
"""

from __future__ import annotations

import pytest
from httpx import AsyncClient
from sqlalchemy import delete
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.vehicle import Vehicle
from app.models.vehicle_share import VehicleShare


async def _vehicle(db_session: AsyncSession, user_id: int, vin: str, name: str) -> None:
    db_session.add(
        Vehicle(
            vin=vin,
            user_id=user_id,
            nickname=name,
            vehicle_type="Car",
            year=2020,
            make="Honda",
            model="Civic",
        )
    )
    await db_session.commit()


@pytest.mark.integration
@pytest.mark.asyncio
class TestGarageMine:
    async def test_admin_sees_own_and_shared_only(
        self,
        client: AsyncClient,
        auth_headers,
        test_user,
        non_admin_user,
        non_admin_headers,
        db_session: AsyncSession,
    ):
        admin_id = int(test_user["id"])
        other_id = int(non_admin_user["id"])
        mine_vin, private_vin, shared_vin = (
            "1HGCM82633A0GTM01",
            "1HGCM82633A0GTP02",
            "1HGCM82633A0GTS03",
        )
        try:
            await _vehicle(db_session, admin_id, mine_vin, "Admin truck")
            await _vehicle(db_session, other_id, private_vin, "Private car")
            await _vehicle(db_session, other_id, shared_vin, "Shared car")

            # The other person shares one of theirs with the admin.
            resp = await client.post(
                f"/api/family/vehicles/{shared_vin}/shares",
                json={"user_id": admin_id, "permission": "write"},
                headers=non_admin_headers,
            )
            assert resp.status_code == 201, resp.text

            resp = await client.get("/api/dashboard", params={"mine": "true"}, headers=auth_headers)
            assert resp.status_code == 200, resp.text
            by_vin = {v["vin"]: v for v in resp.json()["vehicles"]}
            assert mine_vin in by_vin
            assert shared_vin in by_vin
            assert private_vin not in by_vin
            assert by_vin[mine_vin]["owner_user_id"] == admin_id
            assert by_vin[mine_vin]["is_shared_with_me"] is False
            shared = by_vin[shared_vin]
            assert shared["is_shared_with_me"] is True
            assert shared["share_permission"] == "write"
            assert shared["owner_user_id"] == other_id
            assert shared["shared_by_name"]

            # Without `mine` an admin still gets the whole garage.
            resp = await client.get("/api/dashboard", headers=auth_headers)
            assert resp.status_code == 200, resp.text
            assert private_vin in {v["vin"] for v in resp.json()["vehicles"]}
        finally:
            await db_session.execute(
                delete(VehicleShare).where(VehicleShare.vehicle_vin.in_([shared_vin]))
            )
            await db_session.execute(
                delete(Vehicle).where(Vehicle.vin.in_([mine_vin, private_vin, shared_vin]))
            )
            await db_session.commit()
