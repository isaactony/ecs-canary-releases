"""What one release did to customers, from AWS's own records. Usage: python measure/release.py NAME

Reads the ECS deployment and every line the containers logged while it ran, and saves results/NAME.json.
"""

import json
import pathlib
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


service = ["--cluster", "checkout", "--service", "checkout"]
newest = aws("ecs", "list-service-deployments", *service)["serviceDeployments"][0]["serviceDeploymentArn"]
deployment = aws("ecs", "describe-service-deployments", "--service-deployment-arns", newest)["serviceDeployments"][0]
began, ended = seconds(deployment["createdAt"]), seconds(deployment["finishedAt"])

fields = "fields version, status, ms, toMillis(@timestamp) as at"
query = aws(
    "logs", "start-query", "--log-group-name", "/ecs/checkout/app", "--start-time", str(int(began)),
    "--end-time", str(int(ended) + 1), "--query-string",
    'filter path = "/orders" | stats count(*) as n, sum(status >= 500) as failed, sum(ms > 1000) as slow, '
    "min(toMillis(@timestamp)) as first, max(toMillis(@timestamp)) as last by version, bin(10s) | limit 10000",
)["queryId"]  # fmt: skip
while (answer := aws("logs", "get-query-results", "--query-id", query))["status"] in ("Scheduled", "Running"):
    time.sleep(2)

by_version, timeline = defaultdict(Counter), []
for row in answer["results"]:
    cell = {c["field"]: c["value"] for c in row}
    version = cell.get("version", "?")
    for key in ("n", "failed", "slow"):
        by_version[version][key] += int(float(cell[key]))
    at = round(seconds(cell["bin(10s)"].replace(" ", "T") + "+00:00") - began)
    timeline.append([at, version, *(int(float(cell[k])) for k in ("n", "failed", "slow"))])

alarms = {}
for name in ("checkout-errors", "checkout-slow"):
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
pathlib.Path(f"results/{sys.argv[1]}.json").write_text(json.dumps(result, indent=1) + "\n")
print(json.dumps({k: v for k, v in result.items() if k != "every_10_seconds"}, indent=1))
