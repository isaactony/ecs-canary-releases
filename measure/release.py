"""What one release did to customers, from AWS's own records.
Usage: python measure/release.py NAME [HOW MANY RELEASES BACK]

Reads the ECS deployment and every line the containers logged while it ran, and saves results/NAME.json.
"""

import json
import pathlib
import re
import subprocess
import sys
import time
from collections import Counter, defaultdict
from datetime import datetime


def aws(*command):
    out = subprocess.run(["aws", *command, "--output", "json"], check=True, capture_output=True, text=True).stdout  # noqa: S603, S607
    return json.loads(out)


def seconds(text):
    return datetime.fromisoformat(text).timestamp()


back = int(sys.argv[2]) if len(sys.argv) > 2 else 0
service = ["--cluster", "checkout-production", "--service", "checkout-production"]
newest = aws("ecs", "list-service-deployments", *service)["serviceDeployments"][back]["serviceDeploymentArn"]
deployment = aws("ecs", "describe-service-deployments", "--service-deployment-arns", newest)["serviceDeployments"][0]
began, ended = seconds(deployment["createdAt"]), seconds(deployment["finishedAt"])


def count():
    query = aws(
        "logs", "start-query", "--log-group-name", "/ecs/checkout-production/app", "--start-time", str(int(began)),
        "--end-time", str(int(ended) + 1), "--query-string",
        'filter path = "/orders" | stats count(*) as n, sum(status >= 500) as failed, sum(ms > 1000) as slow '
        "by version, bin(10s) | limit 10000",
    )["queryId"]  # fmt: skip
    while (answer := aws("logs", "get-query-results", "--query-id", query))["status"] in ("Scheduled", "Running"):
        time.sleep(2)
    return sorted(({c["field"]: c["value"] for c in row} for row in answer["results"]), key=str)


# CloudWatch finds new log lines a little late, so keep asking until two answers agree.
rows = count()
while time.sleep(20) or (again := count()) != rows:
    rows = again

by_version, timeline = defaultdict(Counter), []
for cell in rows:
    version = cell.get("version", "?")
    for key in ("n", "failed", "slow"):
        by_version[version][key] += int(float(cell[key]))
    at = round(seconds(cell["bin(10s)"].replace(" ", "T") + "+00:00") - began)
    timeline.append([at, version, *(int(float(cell[k])) for k in ("n", "failed", "slow"))])

alarms = {}
for name in ("checkout-production-errors", "checkout-production-slow"):
    history = aws("cloudwatch", "describe-alarm-history", "--alarm-name", name, "--history-item-type", "StateUpdate",
                  "--start-date", deployment["createdAt"], "--end-date", deployment["finishedAt"])  # fmt: skip
    red = [seconds(h["Timestamp"]) for h in history["AlarmHistoryItems"] if h["HistorySummary"].endswith("to ALARM")]
    if red:
        alarms[name] = round(min(red) - began)

result = {
    "release": sys.argv[1],
    "status": deployment["status"],
    "reason": deployment.get("statusReason"),
    "rollback": (deployment.get("rollback") or {}).get("reason"),
    "seconds": round(ended - began),
    "alarm_red_after_seconds": alarms,
    "orders_reaching_a_container": dict(by_version),
    "every_10_seconds": sorted(timeline),
}
saved = re.sub(r"\b\d{12}\b", "ACCOUNT", json.dumps(result, indent=1))
pathlib.Path(f"results/{sys.argv[1]}.json").write_text(saved + "\n")
print(json.dumps({k: v for k, v in result.items() if k != "every_10_seconds"}, indent=1))
