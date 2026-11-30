from pydantic import BaseModel, Field
from app.config import Settings

class ServiceMetrics(BaseModel):
    service_name: str = Field(min_length=1, max_length=100)
    cpu_usage: float = Field(ge=0, le=100)
    memory_usage: float = Field(ge=0, le=100)
    response_time_ms: float = Field(ge=0, allow_inf_nan=False)
    error_rate: float = Field(ge=0, le=100)



def analyze_health(
    metrics: ServiceMetrics,
    settings: Settings,
) -> dict:

    checks = [
        ("CPU usage", metrics.cpu_usage, settings.cpu_threshold),
        ("Memory usage", metrics.memory_usage, settings.memory_threshold),
        ("Response time", metrics.response_time_ms, settings.latency_threshold_ms),
        ("Error rate", metrics.error_rate, settings.error_rate_threshold),
    ]

    issues = []

    for name, value, threshold in checks:
        if value > threshold:
            issues.append(
                f"{name} exceeds threshold ({value} > {threshold})"
            )

    return {
        "service_name": metrics.service_name,
        "status": "warning" if issues else "healthy",
        "issues": issues,
        "checks_passed": len(checks) - len(issues),
        "checks_failed": len(issues),
        "analyzed_by": settings.version,
    }