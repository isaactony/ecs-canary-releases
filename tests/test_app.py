from fastapi.testclient import TestClient

from app.main import app

shop = TestClient(app, headers={"X-App-Version": "4.2"})


def test_order_is_priced():
    answer = shop.post("/orders", json={"product": "tea", "quantity": 2, "country": "KE"})
    assert answer.status_code == 201
    assert answer.json()["total"] == 900


def test_products_have_prices():
    assert shop.get("/products").json()["tea"] == 450


def test_unknown_product_is_refused():
    assert shop.post("/orders", json={"product": "boat", "quantity": 1, "country": "KE"}).status_code == 404


def test_bad_quantity_is_refused():
    assert shop.post("/orders", json={"product": "tea", "quantity": 0, "country": "KE"}).status_code == 422


def test_every_answer_names_its_version():
    assert shop.get("/healthz").headers["X-Version"] == "local"


def test_big_orders_get_free_delivery():
    answer = shop.post("/orders", json={"product": "charger", "quantity": 2, "country": "KE"})
    assert answer.json()["free_delivery"] is True


def test_older_apps_get_a_phone_call():
    order = {"product": "tea", "quantity": 2, "country": "KE"}
    assert "map" in shop.post("/orders", json=order).json()["delivery"]
    assert "call" in shop.post("/orders", json=order, headers={"X-App-Version": "3.1"}).json()["delivery"]


def test_the_oldest_apps_never_say_their_version():
    answer = TestClient(app).post("/orders", json={"product": "tea", "quantity": 2, "country": "KE"})
    assert "call" in answer.json()["delivery"]
