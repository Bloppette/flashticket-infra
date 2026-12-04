# FlashTicket infrastructure labs

This repository contains the practical labs for building and operating the
FlashTicket ticket-ordering service. The labs progress from a hardened Linux
service (TD1), to an asynchronous order pipeline (TD2), and finally to
Terraform, Kubernetes, GitOps, and observability (TD3).

## What you will run

```text
Client
  -> create-order Lambda / Function URL
  -> SQS flashticket-orders
  -> process-order Lambda
  -> DynamoDB orders + idempotency
  -> Kinesis flashticket-sales (OrderConfirmed)

orders-probe in k3d -> create-order
  -> Prometheus / Grafana / Loki / OpenTelemetry Collector
```

LocalStack emulates the AWS services locally. The TD3 Terraform configuration
can create the TD2 AWS resources in LocalStack; k3d runs the Kubernetes and
GitOps part. TD1 is a separate VM exercise and is not provisioned by the
repository's Makefile.

## Requirements

Use Ubuntu on WSL2 for Windows. Run the commands below in the Ubuntu terminal,
not PowerShell. Keep the repository in Ubuntu's Linux filesystem (for example
`~/flashticket-infra`), not under `/mnt/c`, to avoid slow I/O and incorrect
script permissions.

Required tools:

- Docker Desktop with WSL integration enabled for Ubuntu; allocate at least
  4 GiB to Docker for TD2 and preferably 8 GiB for TD3.
- Git, Bash, Make, curl, zip, Python 3, AWS CLI.
- TD2: Node.js 20+, k6.
- TD3: Terraform 1.5+, k3d, kubectl.

From the repository root, install and check the tools:

```bash
bash poste/install-outils.sh --td 2
bash poste/install-outils.sh --td 3
bash poste/check-poste.sh --td 2
bash poste/check-poste.sh --td 3
```

Docker Desktop is installed on Windows, not by the tool-install script. If
`docker` is unavailable in Ubuntu, enable **Docker Desktop → Settings →
Resources → WSL Integration → Ubuntu**.

## Configure LocalStack

Do this in every new Ubuntu terminal before using the AWS CLI:

```bash
cd ~/flashticket-infra
source .env.example
aws sts get-caller-identity
```

The credentials in `.env.example` are intentionally fake and are only for
LocalStack. The file also defines an `aws` shell function that directs CLI
commands to `http://localhost:4566`. Do not replace these with production
credentials when following this local setup.

## TD1 — Hardened Linux service

TD1 is performed on a separate Linux VM. Follow the assignment and course
material in [`docs/`](docs/), then use the configuration examples in
[`vm/`](vm/), [`network/`](network/), and [`iam/`](iam/).

The repository does not automatically create or configure the VM. After
completing the exercise, run its read-only verification script inside the VM:

```bash
sudo bash scripts/verify-td1.sh
```

## TD2 — Run the asynchronous order service

### Start LocalStack and create the resources

From the repository root, with Docker Desktop running:

```bash
docker compose up -d
source .env.example
aws sts get-caller-identity
bash scripts/bootstrap.sh
```

`scripts/bootstrap.sh` creates the SQS main queue and DLQ, DynamoDB tables
(including TTL for idempotency), and the Kinesis stream. It is intended for a
fresh LocalStack instance; use the reset instructions below before recreating
resources.

### Build and deploy the functions

```bash
bash scripts/deploy.sh
```

The deploy script packages and deploys `create-order` and `process-order`,
creates the public Function URL for local use, and connects the SQS queue to
the consumer with partial-batch failure reporting. It prints the Function URL
when deployment finishes.

Get the URL and submit a test order:

```bash
export URL="$(aws lambda get-function-url-config \
  --function-name create-order \
  --query FunctionUrl --output text)"

curl -i -X POST "$URL" \
  -H 'content-type: application/json' \
  -H 'Idempotency-Key: demo-order-001' \
  -d '{"eventId":"concert-2026","seats":2,"email":"guest@example.com"}'
```

A valid request returns `202`; invalid input or a missing idempotency key
returns `400`. The consumer writes the order to DynamoDB and publishes an
`OrderConfirmed` record to Kinesis.

### Test and load the service

```bash
bash scripts/smoke.sh
k6 run -e URL="$URL" loadtest/k6.js
```

The smoke test checks the HTTP API, duplicate idempotency keys, and (by
default) poison-message handling through the DLQ. Its DLQ test can take several
minutes because the queue visibility timeout is 60 seconds. To skip only that
test:

```bash
SMOKE_DLQ=0 bash scripts/smoke.sh
```

The current k6 scenario is tuned for LocalStack: 20 requests/second for 150
seconds. It records its summary in `loadtest/summary.json`.

Useful checks:

```bash
aws dynamodb scan --table-name orders --select COUNT
aws sqs get-queue-url --queue-name flashticket-orders-dlq
aws lambda list-event-source-mappings
aws logs filter-log-events --log-group-name /aws/lambda/process-order
```

## TD3 — GitOps, Kubernetes, and observability

The main TD3 deliverable is the separate Git repository in
[`flashticket-gitops/`](flashticket-gitops/). Its manifests and Helm values are
the desired state Argo CD reads and reconciles:

- `apps/orders-probe/`: Deployment, Service, and ServiceMonitor.
- `bootstrap/`: Argo CD Applications for the probe and observability charts.
- `values/`: Helm configuration for Prometheus/Grafana, Loki, and the
  OpenTelemetry Collector.
- `REPORT-J3.md` and images: TD3 report and screenshots.

The parent repository provides the LocalStack service, Terraform, the Go probe
source, k3d DNS setup, and Makefile shortcuts. Use Terraform for the local
order API backend, then use the GitOps repository for the Kubernetes
deployment.

### 1. Provision the LocalStack backend

If you already created resources using the TD2 CLI bootstrap, reset LocalStack
first so Terraform can own a clean set of resources. **This removes all
LocalStack data.**

```bash
docker compose down -v
docker compose up -d
```

From the parent repository root:

```bash
source .env.example
terraform -chdir=infra init
terraform -chdir=infra validate
terraform -chdir=infra plan
terraform -chdir=infra apply
```

Terraform uses the prebuilt archives `create-order/create-order.zip` and
`process-order-lambda.zip`. Create a local Function URL for the probe and note
the URL returned by the second command:

```bash
aws lambda create-function-url-config \
  --function-name create-order --auth-type NONE
aws lambda get-function-url-config \
  --function-name create-order --query FunctionUrl --output text
```

Function URL authentication `NONE` is for LocalStack only, not production.

### 2. Create k3d and install Argo CD

Run these commands from the **parent repository root**. The Makefile here
creates the cluster, configures cluster DNS for LocalStack, installs Argo CD,
and builds/imports the probe image:

```bash
make cluster
make argocd
make image
```

### 3. Configure and publish the GitOps desired state

Argo CD reads Git, not the local working copy. The Application manifests
currently point to `https://github.com/Saachanmh/flashticket-gitops.git`,
branch `master`. Before syncing:

1. In `flashticket-gitops/apps/orders-probe/deployment.yaml`, set
   `TARGET_URL` to the Function URL from step 1. Use the LocalStack hostname
   that resolves from the k3d pod via the DNS configured by `make cluster`;
   do not use a host-only `localhost` URL.
2. If using a fork or another branch, update `repoURL` and `targetRevision`
   in the relevant files under `flashticket-gitops/bootstrap/`.
3. Commit and push those changes to the Git repository/branch configured in
   the Application manifests. Argo CD cannot see unpushed local edits.

### 4. Sync the Applications

Run from the parent repository root after the GitOps changes are pushed:

```bash
kubectl apply -f flashticket-gitops/bootstrap/kube-prometheus-stack.yaml
kubectl apply -f flashticket-gitops/bootstrap/loki-stack.yaml
kubectl apply -f flashticket-gitops/bootstrap/otel-collector.yaml
kubectl apply -f flashticket-gitops/bootstrap/orders-probe.yml
kubectl get applications -n argocd
kubectl get pods -A
```

The three observability Applications install the Helm charts using the
configuration in `values/`; the probe Application deploys
`apps/orders-probe/` from the GitOps repository. The optional
`bootstrap/observability.yml` currently points to `apps/observability/`, which
is not present in this checkout; use the three chart Applications above
instead.

### 5. Open Argo CD, Grafana, and Prometheus

Run each port-forward in a separate terminal and leave it running:

```bash
kubectl -n argocd port-forward svc/argocd-server 8080:443
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
```

- Argo CD: <https://localhost:8080> — username `admin`; retrieve the generated
  password with the command printed by `make argocd`.
- Grafana: <http://localhost:3000> — the lab values currently set the admin
  password to `flashticket-td3`.
- Prometheus: <http://localhost:9090>.

These are lab credentials and settings; do not reuse them outside the local
environment.

## Stop or reset the environment

Stop LocalStack but keep its persisted volume:

```bash
docker compose down
```

Delete LocalStack data and start over:

```bash
docker compose down -v
docker compose up -d
```

Delete the Kubernetes cluster:

```bash
k3d cluster delete flashticket
```

If Terraform created the resources and you want to remove them before stopping
LocalStack:

```bash
terraform -chdir=infra destroy
```

## Repository map

| Path | Purpose |
|---|---|
| [`flashticket-gitops/`](flashticket-gitops/) | TD3 source of truth: Kubernetes apps, Argo CD Applications, Helm values, and report |
| [`docs/`](docs/) | TD1–TD3 assignments, course material, and checked-in solution references |
| [`functions/`](functions/) | TypeScript `create-order` and Python `process-order` Lambda sources |
| [`scripts/`](scripts/) | TD1 verification and TD2 resource/deployment/smoke scripts |
| [`docker-compose.yml`](docker-compose.yml) | LocalStack service |
| [`infra/`](infra/) | Terraform configuration for LocalStack resources and Lambda functions |
| [`orders-probe/`](orders-probe/) | Go synthetic probe and its Dockerfile |
| [`gitops-modele/`](gitops-modele/) | TD3 starter manifests and values |
| [`poste/`](poste/) | WSL2 workstation setup, tool installation, and readiness checks |

For the detailed exercise requirements, see
[`TD_2_prise_de_commande_asynchrone.md`](TD_2_prise_de_commande_asynchrone.md)
and the TD documents in [`docs/`](docs/).
