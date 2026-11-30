import secrets

import pytest
from fastapi.testclient import TestClient

from app.main import create_app


@pytest.fixture
def client(monkeypatch):
    api_key = secrets.token_urlsafe(32)

    monkeypatch.setenv("API_KEY", api_key)
    monkeypatch.setenv("VERSION", "v2")

    with TestClient(create_app()) as test_client:
        yield test_client, api_key


def test_root(client):
    test_client, _ = client

    response = test_client.get("/")

    assert response.status_code == 200
    assert response.json()["version"] == "v2"


def test_health(client):
    test_client, _ = client

    response = test_client.get("/health")

    assert response.status_code == 200
    assert response.json()["status"] == "healthy"


def test_metrics(client):
    test_client, _ = client

    test_client.get("/")
    response = test_client.get("/metrics")

    assert response.status_code == 200
    assert "http_requests_total" in response.text
    assert "http_request_duration_seconds" in response.text


def test_unauthorized(client):
    test_client, _ = client

    response = test_client.post("/analyze", json={
        "service_name": "example-api",
        "cpu_usage": 50,
        "memory_usage": 60,
        "response_time_ms": 100,
        "error_rate": 1,
    })

    assert response.status_code == 401


def test_authorized(client):
    test_client, api_key = client

    response = test_client.post(
        "/analyze",
        headers={"X-API-Key": api_key},
        json={
            "service_name": "example-api",
            "cpu_usage": 50,
            "memory_usage": 60,
            "response_time_ms": 100,
            "error_rate": 1,
        },
    )

    assert response.status_code == 200
    assert response.json()["analyzed_by"] == "v2"


def test_invalid_input(client):
    test_client, api_key = client

    response = test_client.post(
        "/analyze",
        headers={"X-API-Key": api_key},
        json={
            "service_name": "example-api",
            "cpu_usage": 150,
            "memory_usage": 60,
            "response_time_ms": 100,
            "error_rate": 1,
        },
    )

    assert response.status_code == 422


def test_missing_secret(monkeypatch):
    monkeypatch.setenv("API_KEY", "")

    with pytest.raises(RuntimeError):
        create_app()