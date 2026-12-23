"""Synthetic single-case replay. All times are relative seconds."""
import json
from pathlib import Path
import unittest

SOURCES = {"audit", "suricata", "falco", "crowdsec"}
STAGES = [("falco", "alert"), ("receiver", "delivered"),
          ("operator", "acknowledged"), ("operator", "recovered")]
EVENTS = json.loads(Path(__file__).with_name("events.json").read_text())


def replay(events, heartbeats):
    stages = {}
    duplicates = 0
    seen = set()
    last = -1
    for row in events:
        source, event, t = row["source"], row["event"], row["second"]
        if row["case"] != "training-01" or t < last:
            raise ValueError("Unexpected case or out-of-order timestamp")
        last = t
        if source in SOURCES:
            seen.add(source)
        if event == "observation" and source in SOURCES:
            continue
        if (source, event) == STAGES[0] and event in stages:
            duplicates += 1
            continue
        if len(stages) == len(STAGES) or (source, event) != STAGES[len(stages)]:
            raise ValueError("Invalid transition")
        stages[event] = t
    if len(stages) != len(STAGES):
        raise ValueError("Incomplete delivery or recovery")
    return dict(case="training-01", alerts=1, duplicates=duplicates,
                alert_s=stages["alert"] - events[0]["second"],
                delivery_s=stages["delivered"] - stages["alert"],
                response_s=stages["acknowledged"] - stages["delivered"],
                recovery_s=stages["recovered"] - events[0]["second"],
                missing_heartbeat=sorted(SOURCES - heartbeats),
                no_observations=sorted(SOURCES - seen))


class Replay(unittest.TestCase):
    def test_timeline(self):
        report = replay(EVENTS, SOURCES)
        self.assertEqual(report, dict(case="training-01", alerts=1, duplicates=1,
                                      alert_s=7, delivery_s=8, response_s=30, recovery_s=180,
                                      missing_heartbeat=[], no_observations=[]))
        print(json.dumps(report))

    def test_lost_source_despite_previous_events(self):
        self.assertEqual(replay(EVENTS, SOURCES - {"audit"})["missing_heartbeat"], ["audit"])

    def test_silence_with_heartbeat(self):
        result = replay([e for e in EVENTS if e["source"] != "suricata"], SOURCES)
        self.assertEqual(result["missing_heartbeat"], [])
        self.assertEqual(result["no_observations"], ["suricata"])

    def test_missing_stage(self):
        for stage in ["delivered", "acknowledged", "recovered"]:
            with self.assertRaises(ValueError):
                replay([e for e in EVENTS if e["event"] != stage], SOURCES)


if __name__ == "__main__":
    unittest.main()
