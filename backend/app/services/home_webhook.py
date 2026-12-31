"""Tell Home Assistant and Homebridge about SOS alerts and arrivals.

Homebridge: set `homebridge_webhook_url` to the homebridge-http-webhooks
plugin's address (like http://192.168.1.20:51828). Each person at each saved
place is a sensor (`gt-u<user>-p<place>`, on while they're there), plus one
`gt-sos` sensor that's on during an SOS or possible crash. The website lists
them ready to paste into the plugin's settings.

Home Assistant:

Set `home_assistant_webhook_url` (Safety page on the website, admins) to a
Home Assistant webhook, like http://homeassistant.local:8123/api/webhook/garagetracker_sos.
Each SOS, possible crash, "I'm safe", and every arrive or leave at a saved place
is POSTed there as JSON right away,
so an automation can show it on a wall tablet, flash lights, and so on.
"""

from __future__ import annotations

import logging

import httpx
from sqlalchemy.ext.asyncio import AsyncSession

from app.services.post_commit import after_commit

logger = logging.getLogger(__name__)

SETTING = "home_assistant_webhook_url"
HOMEBRIDGE_SETTING = "homebridge_webhook_url"
SOS_ACCESSORY = "gt-sos"


def place_accessory(user_id: int, place_id: int) -> str:
    """The Homebridge sensor for one person at one place."""
    return f"gt-u{user_id}-p{place_id}"


def homebridge_updates(payload: dict) -> list[tuple[str, bool]]:
    """Which Homebridge sensors an event turns on or off."""
    event = payload.get("event")
    if event in ("arrived", "left") and payload.get("user_id") and payload.get("place_id"):
        return [
            (place_accessory(int(payload["user_id"]), int(payload["place_id"])), event == "arrived")
        ]
    if event in ("sos", "crash"):
        return [(SOS_ACCESSORY, True)]
    if event == "safe":
        return [(SOS_ACCESSORY, False)]
    return []


def notify_home(db: AsyncSession, payload: dict) -> None:
    """Send `payload` to the webhook after the current commit (if one is set)."""

    async def _send(own: AsyncSession) -> None:
        from app.services.settings_service import SettingsService

        row = await SettingsService.get(own, SETTING)
        url = (row.value or "").strip() if row is not None else ""
        bridge_row = await SettingsService.get(own, HOMEBRIDGE_SETTING)
        bridge = (bridge_row.value or "").strip().rstrip("/") if bridge_row is not None else ""
        async with httpx.AsyncClient(timeout=8.0) as client:
            if url.startswith(("http://", "https://")):
                try:
                    await client.post(url, json=payload)
                except httpx.HTTPError as exc:
                    logger.info("Home Assistant webhook failed: %s", exc)
            if bridge.startswith(("http://", "https://")):
                for accessory, state in homebridge_updates(payload):
                    try:
                        await client.get(
                            bridge + "/",
                            params={
                                "accessoryId": accessory,
                                "state": "true" if state else "false",
                            },
                        )
                    except httpx.HTTPError as exc:
                        logger.info("Homebridge webhook failed: %s", exc)

    after_commit(db, _send, label="home automation webhooks")
