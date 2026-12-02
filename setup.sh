#!/usr/bin/env bash

set -euo pipefail

#vars
CLUSTER_NAME="bringits"
ISTIO_VERSION="1.32.0"
TEST_POD="bringits-check"


#requirments

cd "$(dirname "${BASH_SOURCE[0]}")"

echo "[INFO] Checking prerequisites..."

for tool in docker kind kubectl helm; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "[ERROR] Required tool not found: $tool" >&2
        exit 1
    fi
done

if ! docker info >/dev/null 2>&1; then
    echo "[ERROR] Docker daemon is not accessible." >&2
    exit 1
fi

echo "[OK] All prerequisites are available."


# verify .env and create secret 
echo "[INFO] Validating environment configuration..."

if ! awk -F= '
    $1 == "API_KEY" {
        value = substr($0, index($0, "=") + 1)
        sub(/\r$/, "", value)

        if (value ~ /[^[:space:]]/) found = 1
    }
    END { exit !found }
' .env; then
    echo "[ERROR] API_KEY is missing or empty in .env." >&2
    exit 1
fi


#setting up kind and cluster

echo "[INFO] Checking kind cluster..."

if kind get clusters | grep -Fxq "$CLUSTER_NAME"; then
    echo "[INFO] Cluster already exists. Reusing it."
else
    echo "[INFO] Creating kind cluster..."
    kind create cluster --name "$CLUSTER_NAME" --wait 60s
fi

echo "[INFO] Configuring Kubernetes context..."
kind export kubeconfig --name "$CLUSTER_NAME"

echo "[INFO] Waiting for Kubernetes node..."
kubectl wait --for=condition=Ready nodes --all --timeout=120s

echo "[OK] Kubernetes cluster is ready."

# building docker image and importing to the cluster 
echo "[INFO] Building Docker image..."

docker build -t bringits:1.0.0 .

echo "[OK] Build completed"

echo "[INFO] Loading image into kind cluster..."

kind load docker-image bringits:1.0.0 --name "$CLUSTER_NAME"

echo "[OK] Image loaded successfully"

# installing istio on the cluster using helm 

echo "[INFO] Adding Istio Helm repository..."

helm repo add istio https://blob.istio.io/istio-release/charts
helm repo update

echo "[INFO] Installing Istio base chart..."

helm upgrade --install istio-base istio/base \
    --version "$ISTIO_VERSION" \
    --namespace istio-system \
    --create-namespace \
    --set defaultRevision=default \
    --wait

echo "[INFO] Installing Istiod..."

helm upgrade --install istiod istio/istiod \
    --version "$ISTIO_VERSION" \
    --namespace istio-system \
    --wait \
    --timeout 3m

echo "[OK] Istio installation completed."

#running the namespace 

echo "[INFO] Creating application namespace..."

kubectl apply -f k8s/namespace.yaml

echo "[OK] Application namespace configured."


# creating kubernetes secret

echo "[INFO] Creating Kubernetes Secret..."

kubectl create secret generic bringits-secret \
    --namespace app \
    --from-env-file=.env \
    --dry-run=client \
    -o yaml | kubectl apply -f -

echo "[OK] Kubernetes Secret configured."

# deploying application using helm

echo "[INFO] Deploying application with Helm..."

helm upgrade --install bringits ./helm/bringits \
    --namespace app \
    --wait \
    --timeout 3m

echo "[OK] Application deployed successfully."



# verifying application endpoints


cleanup_test_pod() {
    local exit_code=$?
    trap - EXIT

    echo "[INFO] Removing temporary verification pod..."

    kubectl delete pod "$TEST_POD" \
        --namespace app \
        --ignore-not-found=true >/dev/null 2>&1 || true

    exit "$exit_code"
}

trap cleanup_test_pod EXIT

echo "[INFO] Preparing verification pod..."

# Remove a leftover test pod from a previous execution.
kubectl delete pod "$TEST_POD" \
    --namespace app \
    --ignore-not-found=true \
    --wait=true \
    --timeout=30s >/dev/null

# Create a temporary client inside the Istio mesh.
kubectl run "$TEST_POD" \
    --namespace app \
    --image=bringits:1.0.0 \
    --image-pull-policy=Never \
    --restart=Never \
    --command -- python -c "import time; time.sleep(3600)"

echo "[INFO] Waiting for verification pod..."

kubectl wait --for=condition=Ready "pod/$TEST_POD" \
    --namespace app \
    --timeout=120s

# Verify that Istio injected the Envoy sidecar.
CONTAINER_NAMES=$(kubectl get pod "$TEST_POD" \
    --namespace app \
    -o jsonpath='{.spec.initContainers[*].name} {.spec.containers[*].name}')

if [[ " $CONTAINER_NAMES " != *" istio-proxy "* ]]; then
    echo "[ERROR] Istio sidecar was not injected." >&2
    exit 1
fi

echo "[OK] Istio sidecar injection verified."

# Test application endpoints from inside the mesh.
echo "[INFO] Testing application endpoints..."

kubectl exec -i "$TEST_POD" \
    --namespace app \
    -- python - <<'PY'
import json
from urllib.request import urlopen

for path in ("/health", "/metrics"):
    url = f"http://bringits-service{path}"

    with urlopen(url, timeout=5) as response:
        body = response.read().decode()
        status = response.status

    if status != 200:
        raise SystemExit(f"[ERROR] {path} returned HTTP {status}")

    if path == "/health":
        if json.loads(body).get("status") != "healthy":
            raise SystemExit("[ERROR] Application is not healthy")

    elif "# HELP" not in body or "# TYPE" not in body:
        raise SystemExit("[ERROR] Invalid Prometheus metrics response")

    print(f"[OK] {path} returned HTTP {status}")

PY

echo "[OK] Application verification completed."
