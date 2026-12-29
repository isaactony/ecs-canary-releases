"""ECS calls this when the new version is running but no customer can reach it yet.

It sends real orders to the new version through the load balancer's test rule. FAILED makes ECS roll back.
"""

import json
import os
import urllib.request


def ask(path, body=None):
    request = urllib.request.Request(  # noqa: S310, the address comes from Terraform
        os.environ["URL"] + path,
        data=json.dumps(body).encode() if body else None,
        headers={"Content-Type": "application/json", "X-App-Version": "4.2", "X-Canary-Test": os.environ["TOKEN"]},
    )
    with urllib.request.urlopen(request, timeout=5) as answer:  # noqa: S310
        return answer.headers["X-Version"], json.load(answer)


def handler(event, context):
    try:
        for _ in range(10):
            version, order = ask("/orders", {"product": "tea", "quantity": 2, "country": "KE"})
            if order["total"] != 900:
                raise ValueError(f"2 teas should cost 900, not {order['total']}")
    except Exception as problem:  # any surprise here means customers shouldn't see this version
        print(json.dumps({"smoke": "failed", "why": repr(problem)}))
        return {"hookStatus": "FAILED"}
    print(json.dumps({"smoke": "passed", "version": version}))
    return {"hookStatus": "SUCCEEDED"}
