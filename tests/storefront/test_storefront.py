"""
Storefront regression suite (pytest).

Checks the paths a shopper touches, across the order-demo services:

  * catalog    product list, product detail, unknown product
  * stock      stock lookup, restock, stock cache maintenance
  * checkout   place an order, pay, see it fulfilled
  * account    register and log in

The suite runs in random order (pytest-randomly), so each test has to stand
on its own. The seed is printed at the top of every run. To repeat an order:

    pytest tests/storefront/ -v --randomly-seed=<seed>

Standalone run:
    PRODUCT_CATALOG_URL=http://localhost:3005 \
    INVENTORY_URL=http://localhost:3003 \
    ORDER_URL=http://localhost:3002 \
    PAYMENT_URL=http://localhost:3004 \
    USER_SESSION_URL=http://localhost:3006 \
    pytest tests/storefront/ -v
"""

import os
import time
import uuid

import pytest
import requests

PRODUCT_CATALOG_URL = os.environ.get("PRODUCT_CATALOG_URL", "http://localhost:3005")
INVENTORY_URL = os.environ.get("INVENTORY_URL", "http://localhost:3003")
ORDER_URL = os.environ.get("ORDER_URL", "http://localhost:3002")
PAYMENT_URL = os.environ.get("PAYMENT_URL", "http://localhost:3004")
USER_SESSION_URL = os.environ.get("USER_SESSION_URL", "http://localhost:3006")
REQUEST_TIMEOUT_S = float(os.environ.get("STOREFRONT_REQUEST_TIMEOUT_S", "10"))
FULFILL_TIMEOUT_S = float(os.environ.get("STOREFRONT_FULFILL_TIMEOUT_S", "10"))


def _call(method, url, **kwargs):
    try:
        return requests.request(method, url, timeout=REQUEST_TIMEOUT_S, **kwargs)
    except requests.RequestException as exc:
        pytest.fail(f"UNREACHABLE: {method} {url} failed: {exc}")


@pytest.fixture(scope="module")
def stocked_sku():
    """A new sku with 40 units in stock, used by the stock tests."""
    sku = f"SKU-{uuid.uuid4().hex[:8].upper()}"
    resp = _call("POST", f"{INVENTORY_URL}/stock/seed", json={"sku": sku, "qty": 40})
    assert resp.status_code == 200, (
        f"seeding stock for {sku} returned HTTP {resp.status_code}, expected 200. "
        f"body={resp.text!r}"
    )
    return sku


# --- catalog ---------------------------------------------------------------


def test_catalog_lists_products():
    resp = _call("GET", f"{PRODUCT_CATALOG_URL}/products")
    assert resp.status_code == 200, f"expected 200, got {resp.status_code} body={resp.text!r}"
    products = resp.json()
    assert len(products) >= 10, f"expected at least 10 products, got {len(products)}"
    for product in products:
        missing = {"id", "name", "price"} - product.keys()
        assert not missing, f"product {product.get('id')!r} is missing {sorted(missing)}"


def test_product_page_shows_price():
    resp = _call("GET", f"{PRODUCT_CATALOG_URL}/products/BK-001")
    assert resp.status_code == 200, f"expected 200, got {resp.status_code} body={resp.text!r}"
    assert resp.json().get("price") == pytest.approx(14.99)


def test_unknown_product_returns_404():
    resp = _call("GET", f"{PRODUCT_CATALOG_URL}/products/NO-SUCH-SKU")
    assert resp.status_code == 404, f"expected 404, got {resp.status_code} body={resp.text!r}"


# --- stock -----------------------------------------------------------------


def test_stock_lookup_returns_quantity(stocked_sku):
    resp = _call("GET", f"{INVENTORY_URL}/stock/{stocked_sku}")
    assert resp.status_code == 200, f"expected 200, got {resp.status_code} body={resp.text!r}"
    qty = resp.json().get("qty")
    assert isinstance(qty, int) and qty >= 0, f"expected a whole number of units, got {qty!r}"


def test_restock_is_visible_right_away(stocked_sku):
    resp = _call("POST", f"{INVENTORY_URL}/stock/seed", json={"sku": stocked_sku, "qty": 55})
    assert resp.status_code == 200, f"restock returned HTTP {resp.status_code} body={resp.text!r}"

    resp = _call("GET", f"{INVENTORY_URL}/stock/{stocked_sku}")
    assert resp.status_code == 200, f"expected 200, got {resp.status_code} body={resp.text!r}"
    body = resp.json()
    assert body.get("qty") == 55, (
        f"after restocking {stocked_sku} to 55 units, the stock lookup returned "
        f"{body.get('qty')} (source: {body.get('source')})"
    )


def test_stock_cache_can_be_cleared():
    resp = _call("POST", f"{INVENTORY_URL}/cache/flush")
    assert resp.status_code == 200, f"expected 200, got {resp.status_code} body={resp.text!r}"
    assert isinstance(resp.json().get("flushed"), int)


# --- checkout --------------------------------------------------------------


def test_checkout_order_is_fulfilled():
    order_id = f"sf-{uuid.uuid4().hex[:12]}"

    resp = _call("POST", f"{ORDER_URL}/orders", json={"id": order_id, "item": "Hardcover Notebook", "qty": 1})
    assert resp.status_code == 201, (
        f"placing order {order_id} returned HTTP {resp.status_code}, expected 201. body={resp.text!r}"
    )

    resp = _call("POST", f"{PAYMENT_URL}/payments", json={"id": order_id, "amount": 14.99})
    assert resp.status_code == 201, (
        f"paying for order {order_id} returned HTTP {resp.status_code}, expected 201. body={resp.text!r}"
    )

    deadline = time.monotonic() + FULFILL_TIMEOUT_S
    state = None
    while time.monotonic() < deadline:
        resp = _call("GET", f"{INVENTORY_URL}/fulfilled/{order_id}")
        if resp.status_code == 200:
            state = resp.json()
            if state.get("fulfilled") is True:
                return
        time.sleep(0.5)
    pytest.fail(
        f"order {order_id} was not fulfilled within {FULFILL_TIMEOUT_S:.0f}s. last state={state!r}"
    )


# --- account ---------------------------------------------------------------


def test_shopper_can_register_and_log_in():
    email = f"shopper-{uuid.uuid4().hex[:10]}@example.com"
    password = "correct-horse-battery-staple"

    resp = _call("POST", f"{USER_SESSION_URL}/register", json={"email": email, "password": password})
    assert resp.status_code == 201, f"register returned HTTP {resp.status_code} body={resp.text!r}"

    resp = _call("POST", f"{USER_SESSION_URL}/login", json={"email": email, "password": password})
    assert resp.status_code == 200, f"login returned HTTP {resp.status_code} body={resp.text!r}"
    assert resp.json().get("token"), "login did not return a token"
