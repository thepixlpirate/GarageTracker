"""The GarageTracker phone app: info, password sign-in, QR pairing, sessions."""

import pytest
from sqlalchemy import delete

from app.models.garagetracker import AppDevice, AppPairCode


@pytest.fixture
async def clean_devices(db_session, test_user):
    await db_session.execute(delete(AppDevice).where(AppDevice.user_id == test_user["id"]))
    await db_session.execute(delete(AppPairCode).where(AppPairCode.user_id == test_user["id"]))
    await db_session.commit()
    yield
    await db_session.execute(delete(AppDevice).where(AppDevice.user_id == test_user["id"]))
    await db_session.commit()


@pytest.mark.asyncio
async def test_info_says_this_is_garagetracker(client):
    body = (await client.get("/api/app/info")).json()
    assert body["app"] == "GarageTracker"
    assert body["api_version"] == 1
    assert body["auth_mode"] == "local"


@pytest.mark.asyncio
async def test_password_sign_in_then_session_then_api(client, test_user, clean_devices):
    bad = await client.post(
        "/api/app/login", json={"username": test_user["username"], "password": "nope"}
    )
    assert bad.status_code == 401

    signed = await client.post(
        "/api/app/login",
        json={
            "username": test_user["username"],
            "password": "testpassword123",
            "device_name": "Sam's iPhone",
        },
    )
    assert signed.status_code == 200, signed.text
    body = signed.json()
    key = body["device_key"]
    assert key.startswith("gtapp_")

    client.cookies.clear()
    fresh = await client.post("/api/app/session", json={"device_key": key})
    assert fresh.status_code == 200
    session = fresh.json()
    headers = {
        "Authorization": f"Bearer {session['access_token']}",
        "X-CSRF-Token": session["csrf_token"],
    }
    # The session works for normal API calls, writes included.
    me = await client.get("/api/profile/me", headers=headers)
    assert me.status_code == 200
    sharing = await client.put(
        "/api/profile/me/sharing", json={"share_location": True}, headers=headers
    )
    assert sharing.status_code == 200

    devices = (await client.get("/api/app/devices", headers=headers)).json()
    assert [d["name"] for d in devices] == ["Sam's iPhone"]

    # Signing the phone out stops its key working.
    gone = await client.delete(f"/api/app/devices/{body['device_id']}", headers=headers)
    assert gone.status_code == 204
    again = await client.post("/api/app/session", json={"device_key": key})
    assert again.status_code == 401


@pytest.mark.asyncio
async def test_qr_pairing_code_works_once(client, test_user, clean_devices):
    login = await client.post(
        "/api/auth/login",
        json={"username": test_user["username"], "password": "testpassword123"},
    )
    web = {
        "Authorization": f"Bearer {login.json()['access_token']}",
        "X-CSRF-Token": login.json()["csrf_token"],
    }
    made = await client.post("/api/app/codes", headers=web)
    assert made.status_code == 200
    code = made.json()["code"]
    assert len(code) == 8

    client.cookies.clear()
    paired = await client.post("/api/app/pair", json={"code": code.lower(), "device_name": "iPad"})
    assert paired.status_code == 200, paired.text
    assert paired.json()["session"]["user_id"] == test_user["id"]

    reused = await client.post("/api/app/pair", json={"code": code})
    assert reused.status_code == 401


async def _web_headers(client, username, password="testpassword123"):
    login = await client.post("/api/auth/login", json={"username": username, "password": password})
    assert login.status_code == 200, login.text
    return {
        "Authorization": f"Bearer {login.json()['access_token']}",
        "X-CSRF-Token": login.json()["csrf_token"],
    }


@pytest.mark.asyncio
async def test_admin_invites_someone_who_joins_by_code(
    client, db_session, test_user, clean_devices
):
    from app.models.user import User

    web = await _web_headers(client, test_user["username"])
    me = (await client.get("/api/profile/me", headers=web)).json()
    assert me["is_admin"] is True

    made = await client.post("/api/app/invite", json={"name": "Robin Test-Invite"}, headers=web)
    assert made.status_code == 200, made.text
    invite = made.json()
    assert invite["name"] == "Robin Test-Invite"
    try:
        members = (await client.get("/api/app/members", headers=web)).json()
        mine = [m for m in members if m["is_you"]]
        assert mine and mine[0]["user_id"] == test_user["id"]
        assert any(m["user_id"] == invite["user_id"] for m in members)

        client.cookies.clear()
        paired = await client.post(
            "/api/app/pair", json={"code": invite["code"], "device_name": "Robin's iPhone"}
        )
        assert paired.status_code == 200, paired.text
        assert paired.json()["session"]["user_id"] == invite["user_id"]

        # A fresh code for the same person, e.g. a new phone.
        web = await _web_headers(client, test_user["username"])
        again = await client.post(
            "/api/app/invite", json={"user_id": invite["user_id"]}, headers=web
        )
        assert again.status_code == 200
        assert again.json()["user_id"] == invite["user_id"]
    finally:
        await db_session.execute(delete(AppDevice).where(AppDevice.user_id == invite["user_id"]))
        await db_session.execute(
            delete(AppPairCode).where(AppPairCode.user_id == invite["user_id"])
        )
        await db_session.execute(delete(User).where(User.id == invite["user_id"]))
        await db_session.commit()


@pytest.mark.asyncio
async def test_only_an_admin_can_invite(client, non_admin_headers):
    web = non_admin_headers
    refused = await client.post("/api/app/invite", json={"name": "Nope"}, headers=web)
    assert refused.status_code == 403
    me = (await client.get("/api/profile/me", headers=web)).json()
    assert me["is_admin"] is False


@pytest.mark.asyncio
async def test_invite_without_a_group_joins_the_inviters_groups(
    client, db_session, test_user, clean_devices
):
    """Someone in no group would see nobody, so an invite without a group
    puts them in the inviter's groups."""
    from app.models.garagetracker import Circle, CircleMember
    from app.models.user import User

    web = await _web_headers(client, test_user["username"])
    made_group = await client.post("/api/circles", json={"name": "Invite test group"}, headers=web)
    assert made_group.status_code == 200, made_group.text
    circle_id = made_group.json()["id"]
    invite = None
    try:
        made = await client.post("/api/app/invite", json={"name": "Casey Test-Group"}, headers=web)
        assert made.status_code == 200, made.text
        invite = made.json()
        row = await db_session.get(CircleMember, (circle_id, invite["user_id"]))
        assert row is not None
    finally:
        if invite:
            await db_session.execute(
                delete(CircleMember).where(CircleMember.user_id == invite["user_id"])
            )
            await db_session.execute(
                delete(AppPairCode).where(AppPairCode.user_id == invite["user_id"])
            )
            await db_session.execute(delete(User).where(User.id == invite["user_id"]))
        await db_session.execute(delete(CircleMember).where(CircleMember.circle_id == circle_id))
        await db_session.execute(delete(Circle).where(Circle.id == circle_id))
        await db_session.commit()


@pytest.mark.asyncio
async def test_invited_person_can_be_deleted_after_using_the_app(
    client, db_session, test_user, clean_devices
):
    """Invite someone, they pair and share, then the admin removes them in
    the app and deletes them on the website. Nothing they touched may block it."""
    from app.models.garagetracker import CircleMember
    from app.models.user import User

    web = await _web_headers(client, test_user["username"])
    made = await client.post("/api/app/invite", json={"name": "Del Test-Person"}, headers=web)
    assert made.status_code == 200, made.text
    invite = made.json()
    try:
        client.cookies.clear()
        paired = await client.post(
            "/api/app/pair", json={"code": invite["code"], "device_name": "Test phone"}
        )
        assert paired.status_code == 200, paired.text
        session = paired.json()["session"]
        theirs = {
            "Authorization": f"Bearer {session['access_token']}",
            "X-CSRF-Token": session["csrf_token"],
        }
        shared = await client.put(
            "/api/profile/me/sharing", json={"share_location": True}, headers=theirs
        )
        assert shared.status_code == 200, shared.text
        tracker = await client.post(
            "/api/profile/me/trackers", json={"label": "Phone"}, headers=theirs
        )
        assert tracker.status_code in (200, 201), tracker.text

        client.cookies.clear()
        web = await _web_headers(client, test_user["username"])
        removed = await client.delete(f"/api/app/members/{invite['user_id']}", headers=web)
        assert removed.status_code == 204, removed.text
        gone = await client.delete(f"/api/auth/users/{invite['user_id']}", headers=web)
        assert gone.status_code == 204, gone.text
        assert await db_session.get(User, invite["user_id"]) is None
    finally:
        await db_session.rollback()
        await db_session.execute(
            delete(CircleMember).where(CircleMember.user_id == invite["user_id"])
        )
        await db_session.execute(delete(AppDevice).where(AppDevice.user_id == invite["user_id"]))
        await db_session.execute(
            delete(AppPairCode).where(AppPairCode.user_id == invite["user_id"])
        )
        await db_session.execute(delete(User).where(User.id == invite["user_id"]))
        await db_session.commit()
