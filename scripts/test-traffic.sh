
#!/usr/bin/env bash

set -Eeuo pipefail

NAMESPACE="app"
IMAGE="bringits:1.0.0"
RUN_ID="traffic-$(date +%s)-${RANDOM}"
SERVICE_URL="http://bringits-service.app.svc.cluster.local/?run_id=${RUN_ID}"
TOTAL_REQUESTS=100

TEST_POD="traffic-test-$(date +%s)-${RANDOM}"

# Verify prerequisites.
if ! command -v kubectl >/dev/null 2>&1; then
    echo "[ERROR] kubectl is not installed." >&2
    exit 1
fi

if ! kubectl cluster-info >/dev/null 2>&1; then
    echo "[ERROR] Cannot connect to Kubernetes cluster." >&2
    exit 1
fi

# Remove the temporary Pod when the script exits.
cleanup_test_pod() {
    local exit_code=$?
    trap - EXIT

    echo "[INFO] Removing temporary traffic test pod..."

    kubectl delete pod "$TEST_POD" \
        --namespace "$NAMESPACE" \
        --ignore-not-found=true \
        --wait=true \
        --timeout=30s >/dev/null 2>&1 || true

    exit "$exit_code"
}

trap cleanup_test_pod EXIT

# Verify application workloads.
for deployment in app-v1 app-v2; do
    echo "[INFO] Checking deployment: $deployment"

    kubectl rollout status "deployment/$deployment" \
        --namespace "$NAMESPACE" \
        --timeout=60s
done

kubectl get service bringits-service \
    --namespace "$NAMESPACE" >/dev/null

echo "[OK] Application workloads and Service are available."

# Create temporary client inside the Istio mesh.
echo "[INFO] Creating temporary traffic test pod..."

kubectl run "$TEST_POD" \
    --namespace "$NAMESPACE" \
    --image="$IMAGE" \
    --image-pull-policy=Never \
    --restart=Never \
    --command -- python -c "import time; time.sleep(3600)"

# Wait for Pod readiness.
echo "[INFO] Waiting for traffic test pod..."

kubectl wait --for=condition=Ready "pod/$TEST_POD" \
    --namespace "$NAMESPACE" \
    --timeout=120s

# Verify Istio sidecar injection.
CONTAINER_NAMES=$(kubectl get pod "$TEST_POD" \
    --namespace "$NAMESPACE" \
    -o jsonpath='{.spec.initContainers[*].name} {.spec.containers[*].name}')

if [[ " $CONTAINER_NAMES " != *" istio-proxy "* ]]; then
    echo "[ERROR] Istio sidecar was not injected." >&2
    exit 1
fi

echo "[OK] Istio sidecar injection verified."

# Execute the traffic test inside the temporary Pod.
echo "[INFO] Starting traffic test..."
echo "[INFO] Traffic test Run ID: $RUN_ID"

kubectl exec -i "$TEST_POD" \
    --namespace "$NAMESPACE" \
    -- python - "$SERVICE_URL" "$TOTAL_REQUESTS" <<'PY'

import json
import sys
from collections import Counter
from urllib.request import urlopen

service_url = sys.argv[1]
total_requests = int(sys.argv[2])

expected_versions = ("v1", "v2")

counts = Counter()
failed_requests = 0
unexpected_versions = 0

print(f"[INFO] Sending {total_requests} requests...")

for request_number in range(1, total_requests + 1):
    try:
        with urlopen(service_url, timeout=5) as response:
            if response.status != 200:
                raise RuntimeError(
                    f"Unexpected HTTP status: {response.status}"
                )

            payload = json.loads(
                response.read().decode("utf-8")
            )

        version = payload.get("version")

        if version not in expected_versions:
            unexpected_versions += 1
            print(
                f"[ERROR] Request {request_number}: "
                f"Unexpected version: {version!r}"
            )
            continue

        counts[version] += 1

    except Exception as error:
        failed_requests += 1
        print(
            f"[ERROR] Request {request_number} failed: {error}"
        )

# Calculate the observed distribution.
recognized_responses = sum(counts.values())

print("\n========== TRAFFIC RESULTS ==========\n")

for version in expected_versions:
    count = counts[version]

    percentage = (
        count / recognized_responses * 100
        if recognized_responses
        else 0
    )

    print(
        f"{version}: {count} requests "
        f"({percentage:.1f}%)"
    )

print(f"\nTotal attempts: {total_requests}")
print(f"Recognized responses: {recognized_responses}")
print(f"Failed requests: {failed_requests}")
print(f"Unexpected versions: {unexpected_versions}")

print("\n=====================================\n")

if failed_requests or unexpected_versions:
    raise SystemExit("[ERROR] Traffic test failed.")

if recognized_responses != total_requests:
    raise SystemExit("[ERROR] Not all requests were accounted for.")

print("[OK] Traffic test completed successfully.")

PY

echo "[OK] Traffic verification finished."
