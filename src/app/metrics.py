"""Prometheus metrics.

Prometheus *pulls* metrics: it calls GET /metrics every few seconds and stores the numbers.
The app only has to keep counters in memory and print them in the Prometheus text format.
"""

import time

from fastapi import Request
from prometheus_client import Counter, Histogram

REQUESTS = Counter(
    "http_requests_total",
    "Total HTTP requests",
    ["method", "path", "status"],
)
LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["method", "path"],
)


async def metrics_middleware(request: Request, call_next):
    start = time.perf_counter()
    status = "500"  # stays 500 if the handler raises and there is no response
    try:
        response = await call_next(request)
        status = str(response.status_code)
        return response
    finally:
        # Use the route *template* ("/matches/{match_id}"), not the raw URL ("/matches/42").
        # One label value per URL would create unbounded series ("cardinality explosion").
        route = request.scope.get("route")
        path = getattr(route, "path", "unmatched")
        LATENCY.labels(request.method, path).observe(time.perf_counter() - start)
        REQUESTS.labels(request.method, path, status).inc()
