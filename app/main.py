"""A small checkout service. The products and orders are invented."""

import json
import os
import time
import uuid

from fastapi import FastAPI, HTTPException, Request
from pydantic import BaseModel, Field

VERSION = os.environ.get("VERSION", "local")
PRICES = {"tea": 450, "bread": 65, "charger": 1200, "shirt": 1500}

app = FastAPI(title="checkout")


class Order(BaseModel):
    product: str
    quantity: int = Field(gt=0, le=100)
    country: str = Field(pattern="^[A-Z]{2}$")


@app.middleware("http")
async def record(request: Request, call_next):
    """One JSON line per request, and the version in a header, so every answer can be traced to a release."""
    began, status = time.perf_counter(), 500
    try:
        response = await call_next(request)
        status = response.status_code
        response.headers["X-Version"] = VERSION
        return response
    finally:
        if request.url.path != "/healthz":
            took = round((time.perf_counter() - began) * 1000, 1)
            print(json.dumps({"version": VERSION, "path": request.url.path, "status": status, "ms": took}), flush=True)


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


@app.get("/products")
def products():
    return PRICES


@app.get("/version")
def version():
    return {"version": VERSION}


def check_stock(product):
    """Stands in for asking a supplier, who takes their time."""
    time.sleep(1.2)


@app.post("/orders", status_code=201)
def order(wanted: Order):
    if wanted.product not in PRICES:
        raise HTTPException(404, "No such product")
    check_stock(wanted.product)
    total = PRICES[wanted.product] * wanted.quantity
    return {"id": str(uuid.uuid4()), "total": total, "currency": "KES", "free_delivery": total >= 2000}
