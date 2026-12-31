"""Which Homebridge sensors each smart-home event turns on or off."""

from app.services.home_webhook import SOS_ACCESSORY, homebridge_updates, place_accessory


def test_arrive_and_leave_flip_that_persons_place_sensor():
    assert homebridge_updates({"event": "arrived", "user_id": 3, "place_id": 7}) == [
        ("gt-u3-p7", True)
    ]
    assert homebridge_updates({"event": "left", "user_id": 3, "place_id": 7}) == [
        ("gt-u3-p7", False)
    ]
    assert place_accessory(3, 7) == "gt-u3-p7"


def test_sos_and_crash_turn_on_the_sos_sensor_and_safe_turns_it_off():
    assert homebridge_updates({"event": "sos"}) == [(SOS_ACCESSORY, True)]
    assert homebridge_updates({"event": "crash"}) == [(SOS_ACCESSORY, True)]
    assert homebridge_updates({"event": "safe"}) == [(SOS_ACCESSORY, False)]


def test_other_events_change_nothing():
    assert homebridge_updates({"event": "arrived"}) == []
    assert homebridge_updates({"event": "low_battery"}) == []
