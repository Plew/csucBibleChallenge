#!/usr/bin/env python3
"""Summarize saved burst results without contacting a running application."""
import json
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
results = json.loads((root / "results.json").read_text())
summary = []
for stage in results:
    presence = [journey.get("presence", {}) for journey in stage["journeys"]]
    summary.append({
        "users": stage["users"], "successful_journeys": stage["successful_journeys"],
        "ramp_seconds": stage["ramp_seconds"], "elapsed_seconds": stage["elapsed_seconds"],
        "http_journey_p95_seconds": stage["http_journey_p95_seconds"],
        "endpoint_p95_seconds": {name: stats["p95_seconds"] for name, stats in stage["steps"].items() if not name.startswith("redirect:")},
        "http_errors": sum(stats["errors"] for stats in stage["steps"].values()),
        "presence_payload_bytes_received": sum(item.get("bytes", 0) for item in presence),
        "presence_heartbeats_sent": sum(item.get("heartbeats", 0) for item in presence),
        "error_samples": [journey["error"] for journey in stage["journeys"] if not journey["ok"]][:5]
    })
samples = []
for line in (root / "resources.jsonl").read_text().splitlines():
    # Some Docker Desktop CLI versions prefix ANSI screen-control sequences.
    line = line[line.find("{"):]
    try:
        sample = json.loads(line)
        float(sample["CPUPerc"].rstrip("%"))
        float(sample["MemPerc"].rstrip("%"))
        samples.append(sample)
    except (json.JSONDecodeError, ValueError, KeyError):
        pass
log = (root / "shared/server.log").read_text()
output = {
    "stages": summary,
    "peak_container_cpu_percent": max((float(row["CPUPerc"].rstrip("%")) for row in samples), default=None),
    "peak_container_memory_percent": max((float(row["MemPerc"].rstrip("%")) for row in samples), default=None),
    "busy_exception_mentions": len(re.findall(r"SQLite3::BusyException|database is locked", log)),
    "database_summary": (root / "database-summary.json").read_text() if (root / "database-summary.json").exists() else "Still running"
}
print(json.dumps(output, indent=2))
