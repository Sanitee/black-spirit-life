"""Timestamp-only fishing activity. No timer or personal profile is required."""

from datetime import datetime, timezone
from uuid import uuid4


def stamp(value, label):
    if not isinstance(value, str) or len(value) > 80:
        raise ValueError(f"Choose a valid {label} time.")
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as error:
        raise ValueError(f"Choose a valid {label} time.") from error
    if result.tzinfo is None:
        raise ValueError(f"The {label} time needs a time zone.")
    return result.astimezone(timezone.utc)


def iso(value):
    return value.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def normalize(record, *, now=None):
    now = now or datetime.now(timezone.utc)
    if not isinstance(record, dict):
        raise ValueError("Session history is invalid.")
    identity = record.get("id")
    if not isinstance(identity, str) or not 1 <= len(identity) <= 80:
        raise ValueError("Session history has no identity.")
    start = stamp(record.get("startedAt"), "start")
    end = stamp(record["endedAt"], "stop") if record.get("endedAt") else None
    finish = end or now
    if start > now or finish > now:
        raise ValueError("Session times cannot be in the future.")
    if finish < start:
        raise ValueError("Stop must be after Start.")
    raw_breaks = record.get("breaks", [])
    if not isinstance(raw_breaks, list) or len(raw_breaks) > 500:
        raise ValueError("Session breaks are invalid.")
    breaks = []
    for item in raw_breaks:
        if not isinstance(item, dict):
            raise ValueError("Session breaks are invalid.")
        left = stamp(item.get("startedAt"), "break start")
        right = stamp(item["endedAt"], "break end") if item.get("endedAt") else None
        if end and right is None:
            raise ValueError("A stopped session needs an end for each break.")
        if left < start or left > finish or (right and (right < left or right > finish)):
            raise ValueError("Keep each break inside the session, with its end after its start.")
        breaks.append((left, right))
    breaks.sort(key=lambda item: item[0])
    previous = start
    for left, right in breaks:
        if left < previous:
            raise ValueError("Breaks cannot overlap.")
        previous = right or finish
    if sum(right is None for _, right in breaks) > 1 or any(right is None for _, right in breaks[:-1]):
        raise ValueError("Only the last break can still be open.")
    return {
        "id": identity, "startedAt": iso(start), "endedAt": iso(end) if end else None,
        "breaks": [{"startedAt": iso(left), "endedAt": iso(right) if right else None} for left, right in breaks],
    }


def timing(record):
    if not record.get("endedAt"):
        raise ValueError("Stop the session before saving the haul.")
    start, end = stamp(record["startedAt"], "start"), stamp(record["endedAt"], "stop")
    gross = (end - start).total_seconds()
    away = sum((stamp(item["endedAt"], "break end") - stamp(item["startedAt"], "break start")).total_seconds() for item in record["breaks"])
    if gross <= away:
        raise ValueError("The session needs some fishing time.")
    minutes = max(1, int((gross - away) / 60 + .5))
    return {"startedAt": record["startedAt"], "endedAt": record["endedAt"], "caughtAt": record["endedAt"],
            "durationMinutes": minutes, "excludedMinutes": max(0, int(gross / 60 + .5) - minutes)}


def transition(current, action, *, now=None, changes=None):
    now = now or datetime.now(timezone.utc)
    at = iso(now)
    if action == "start":
        if current:
            raise ValueError("Save this haul or discard its session before starting another.")
        return {"id": str(uuid4()), "startedAt": at, "endedAt": None, "breaks": []}
    if not current:
        raise ValueError("There is no open session.")
    record = normalize(current, now=now)
    if action == "discard":
        return None
    if action == "edit":
        if not isinstance(changes, dict):
            raise ValueError("Session changes are invalid.")
        # Editing history cannot silently change the running/stopped state.
        edited = normalize({**changes, "id": record["id"]}, now=now)
        if bool(edited["endedAt"]) != bool(record["endedAt"]):
            raise ValueError("Use Stop to finish the session.")
        if not edited["endedAt"] and bool(edited["breaks"] and edited["breaks"][-1]["endedAt"] is None) != bool(record["breaks"] and record["breaks"][-1]["endedAt"] is None):
            raise ValueError("Use Pause or Continue to change the session state.")
        return edited
    if record["endedAt"]:
        raise ValueError("This session has stopped.")
    paused = bool(record["breaks"] and record["breaks"][-1]["endedAt"] is None)
    if action == "pause" and not paused:
        record["breaks"].append({"startedAt": at, "endedAt": None})
    elif action == "resume" and paused:
        record["breaks"][-1]["endedAt"] = at
    elif action == "stop":
        record["endedAt"] = at
        if paused:
            record["breaks"][-1]["endedAt"] = at
    else:
        raise ValueError("This session changed. Open it again.")
    return normalize(record, now=now)
