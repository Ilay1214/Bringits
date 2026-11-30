import time

from fastapi import Request
from prometheus_client import Counter, Histogram

REQUEST_COUNT = Counter(
    "http_requests_total",
    "Total number of HTTP requests",
    ["status_code"],
)

REQUEST_DURATION = Histogram(
    "http_request_duration_seconds",
    "HTTP request processing duration in seconds",
)


async def collect_metrics(request: Request, call_next):
    if request.url.path in {"/health", "/metrics"}:
        return await call_next(request)

    start_time = time.perf_counter()
    status_code = 500

    try:
        response = await call_next(request)
        status_code = response.status_code
        return response

    finally:
        duration = time.perf_counter() - start_time

        REQUEST_COUNT.labels(
            status_code=str(status_code)
        ).inc()

        REQUEST_DURATION.observe(duration)