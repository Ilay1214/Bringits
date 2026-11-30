import pytest

from app.analyzer import ServiceMetrics, analyze_health
from app.config import Settings


@pytest.fixture
def settings():
    return Settings(
        app_name="test-service",
        app_env="testing",
        version="v1",
        log_level="INFO",
        cpu_threshold=80,
        memory_threshold=85,
        latency_threshold_ms=300,
        error_rate_threshold=5,
        api_key="test-placeholder",
    )


def test_healthy_service(settings):
    metrics = ServiceMetrics(
        service_name="example-api",
        cpu_usage=50,
        memory_usage=60,
        response_time_ms=100,
        error_rate=1,
    )

    result = analyze_health(metrics, settings)

    assert result["status"] == "healthy"
    assert result["checks_passed"] == 4
    assert result["checks_failed"] == 0


def test_unhealthy_service(settings):
    metrics = ServiceMetrics(
        service_name="example-api",
        cpu_usage=95,
        memory_usage=60,
        response_time_ms=450,
        error_rate=1,
    )

    result = analyze_health(metrics, settings)

    assert result["status"] == "warning"
    assert result["checks_failed"] == 2
    assert result["checks_passed"] == 2


def test_threshold_boundary(settings):
    metrics = ServiceMetrics(
        service_name="example-api",
        cpu_usage=80,
        memory_usage=85,
        response_time_ms=300,
        error_rate=5,
    )

    result = analyze_health(metrics, settings)

    assert result["status"] == "healthy"