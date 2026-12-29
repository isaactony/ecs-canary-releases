from fastapi.testclient import TestClient

from app.main import app

shop = TestClient(app)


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


def test_tax_is_shown():
    answer = shop.post("/orders", json={"product": "tea", "quantity": 2, "country": "KE"})
    assert answer.json()["tax"] == 144
