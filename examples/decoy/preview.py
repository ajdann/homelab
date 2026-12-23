"""Preview one strictly bounded synthetic receiver summary offline."""
from datetime import datetime, timezone
import json


def preview(event):
    if set(event) != {"minute", "category", "count"} or event["category"] != "synthetic":
        raise ValueError("Unexpected fields or category")
    n = event["count"]
    if type(n) is not int or not 1 <= n <= 60:
        raise ValueError("Invalid count")
    minute = datetime.strptime(event["minute"], "%Y-%m-%dT%H:%MZ").replace(tzinfo=timezone.utc)
    stamp = minute.isoformat()
    case = {"id": "DEMO-67", "source": "synthetic", "minute": stamp, "count": n}
    return json.dumps(case), f"<article><h2>DEMO-67 · synthetic</h2>{stamp} · {n} events</article>"


if __name__ == "__main__":
    sample = dict(minute="2026-01-01T12:00Z", category="synthetic", count=3)
    print(*preview(sample), sep="\n")
    for extra in ({"raw": "discard"}, {"count": 61}, {"count": True}, {"category": "unknown"}):
        try:
            preview({**sample, **extra})
        except ValueError:
            continue
        raise SystemExit("Invalid event accepted")
