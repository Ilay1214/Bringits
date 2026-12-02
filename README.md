# BringITS DevOps Assignment

A small FastAPI service deployed locally on Kubernetes using kind, Helm, and Istio.

The project demonstrates containerization, Kubernetes deployments, Helm-based configuration, service-mesh traffic management, mutual TLS (mTLS), and Prometheus metrics.

The same Docker image runs as two Deployments, `app-v1` and `app-v2`, in the `app` namespace. Each deployment returns its configured `VERSION` environment variable from the root endpoint.

Istio distributes traffic between the workloads using weighted routing: 90% to v1 and 10% to v2. Sidecar injection is enabled for the namespace, with strict mTLS enforced between workloads.

## Architecture

```text
                  Client Pod
                      |
                      v
               Client Envoy
                      |
             Istio Routing Rules
                 90% / 10%
                      |
              mTLS encrypted
                      |
             Destination Envoy
                      |
                 FastAPI App
                  /       \
               app-v1    app-v2
                90%        10%
```

Both application workloads use the same Docker image but receive different `VERSION` environment variables.

## Requirements

- Docker with the daemon running and Linux container support enabled.
- kind
- kubectl
- Helm
- Git
- Bash
- An active internet connection to download container images and Helm charts.

### Supported environments

- Linux: Native Bash terminal.
- macOS: Bash terminal.
- Windows: Git Bash or WSL2 with Ubuntu.

Windows users must have Docker Desktop running with Linux containers enabled. When using WSL2, enable Docker Desktop integration for the Ubuntu distribution.

Ensure Docker, kind, kubectl, Helm, and Bash are accessible from the same terminal environment.

## Installation and configuration

Clone the repository:

```bash
git clone https://github.com/Ilay1214/Bringits.git
cd Bringits
```

### Environment configuration

Create a local file named `.env` in the repository root.

Add the following variable:

```dotenv
API_KEY=your-generated-random-secret
```

Replace the example value with a long, randomly generated string.

The `.env.example` file provides the expected configuration format.

**Important:**
- The application requires a non-empty `API_KEY` at startup.
- Keep `.env` local. It is excluded through `.gitignore`.
- Never commit credentials or secrets to the repository.
- During setup, the script creates or updates the Kubernetes Secret named `bringits-secret` in the `app` namespace.

## Deployment

Run the setup script:

```bash
bash setup.sh
```

The script performs the following operations:

1. Checks that the required tools are installed and Docker is accessible.
2. Validates the local `.env` configuration.
3. Creates a kind cluster named `bringits`, or reuses it if it already exists.
4. Configures the Kubernetes context.
5. Builds the Docker image tagged `bringits:1.0.0`.
6. Loads the image into the kind cluster.
7. Installs Istio 1.32.0 using Helm.
8. Configures the application namespace and Istio sidecar injection.
9. Creates or updates the Kubernetes Secret.
10. Deploys the application using the Helm chart.
11. Verifies Istio sidecar injection.
12. Checks the `/health` and `/metrics` endpoints from a temporary pod inside the mesh.
13. Removes the temporary verification pod.

After successful execution, the application workloads should be running in the `app` namespace.

The script switches the current Kubernetes context to `kind-bringits`.

## Traffic distribution testing

A standalone script is provided to verify Istio traffic distribution independently of the initial setup.

Run:

```bash
bash scripts/test-traffic.sh
```

The script:

1. Creates a temporary client pod inside the `app` namespace.
2. Verifies Istio sidecar injection.
3. Sends 100 HTTP requests to `bringits-service`.
4. Counts the responses received from each application version.
5. Prints the request count and percentage for each version.
6. Removes the temporary pod when execution finishes.

Example output:

```text
v1: 86 requests (86.0%)
v2: 14 requests (14.0%)
```

The configured routing weights are 90/10. Individual test results may vary because Istio applies weighted routing per request rather than enforcing an exact quota for every batch of 100 requests.

Each test execution uses a unique Run ID, allowing its requests to be independently identified in application Pod logs.

## Deployment verification

Inspect the Kubernetes resources:

```bash
kubectl get deployments,pods,services -n app
```

Inspect Istio configuration:

```bash
kubectl get virtualservice,destinationrule,peerauthentication -n app
```

Inspect application logs:

```bash
kubectl logs -n app deployment/app-v1 -c app
```

The Helm chart includes:

- Startup, liveness, and readiness probes using `/health`.
- CPU requests of `100m` and limits of `500m`.
- Memory requests of `128Mi` and limits of `256Mi`.

The image configuration, resource settings, replica count, and routing weights are defined in:

```text
helm/bringits/values.yaml
```

## Application endpoints

The service exposes the following endpoints:

| Method | Endpoint | Description |
|---|---|---|
| GET | `/` | Returns service information, version, and environment. |
| GET | `/health` | Returns the application health status. |
| GET | `/metrics` | Exposes metrics in Prometheus exposition format. |
| POST | `/analyze` | Analyzes submitted service metrics against configured thresholds. |

The `/analyze` endpoint requires API key authentication through the `X-API-Key` HTTP header.

### Accessing the application locally

To access the service from your machine, use Kubernetes port forwarding:

```bash
kubectl port-forward -n app service/bringits-service 8080:80
```

In another terminal:

```bash
curl http://localhost:8080/
curl http://localhost:8080/health
curl http://localhost:8080/metrics
```

Port forwarding connects to one application pod. Use the traffic testing script to verify the Istio traffic distribution across both versions.

## Application tests

The Python application tests can be executed locally using Python 3.13.

Create and activate a virtual environment:

```bash
python3 -m venv .venv
source .venv/bin/activate
```

Install development dependencies and run the tests:

```bash
python -m pip install -r requirements-dev.txt
python -m pytest -q
```

These tests run locally and do not require a Kubernetes cluster.

## Known limitations 

### Image updates

The current setup uses a static Docker image tag: `bringits:1.0.0`, with `imagePullPolicy: IfNotPresent`.

The deployment is designed primarily for initial environment provisioning.

Rebuilding an image with the same tag does not automatically trigger a Kubernetes rollout because the Deployment's Pod template has not changed. Existing pods may therefore continue running previously deployed application code.

For a production-oriented deployment workflow, immutable image tags (for example, Git commit SHA-based tags) and controlled rolling updates would provide better deployment traceability and predictable application updates.


## Cleanup

To remove the entire local Kubernetes environment, run:

```bash
kind delete cluster --name bringits
```

This deletes the kind cluster and all Kubernetes resources deployed inside it.

The local `.env` file remains in the repository directory and must be managed separately.