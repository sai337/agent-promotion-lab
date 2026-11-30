# Laptop runbook: sandbox platform + sbx-to-prod promotion + vLLM CPU/GPU

Order matters: run one kind cluster at a time on a laptop. Each step ends with a check that tells you it worked.

## 0. Once: tools and Docker resources

| Tool | Why | macOS |
|---|---|---|
| Docker Desktop, 8 CPU / 16 GB RAM / 60 GB disk | kind clusters, image builds | Settings > Resources |
| kind, kubectl, helm | clusters, charts | `brew install kind kubectl helm` |
| Python 3.12+, git | agentctl, oslab, inflab | `brew install python@3.12 git` |
| Go 1.24+, envsubst | Agent Substrate installer builds from pinned source | `brew install go gettext` |

```bash
mkdir -p ~/labs && cd ~/labs
for r in openshell-eks-lab agent-substrate-lab agent-promotion-lab inference-lab; do git clone https://github.com/sai337/$r; done
```

Apple silicon: kind runs arm64 Linux. The agent images here build natively. For vLLM CPU see step 3.

## 1. NVIDIA OpenShell platform + agent promotion sbx -> staging -> canary -> prod (one command, ~20 min)

```bash
cd ~/labs/agent-promotion-lab
python3 -m venv .venv && . .venv/bin/activate && pip install -e '.[test]'
make sbx-promote
```

What it does, in order (all of it is `e2e/promote-kind.sh`, the same script CI runs):

1. Clones openshell-eks-lab into `.work/` and runs its `e2e/up.sh`: kind cluster `oslab`, Calico (egress NetworkPolicy),
   Agent Sandbox CRDs, **OpenShell gateway via its Helm chart** (`oci://ghcr.io/nvidia/openshell/helm-chart`, version from `versions.env`, telemetry off), OpenShell CLI.
2. Runs the 18-case hostile-agent security suite (G1 platform).
3. Builds **agent-base** (`images/agent-base`) and the package-advisor agent on top of it, loads it into kind.
4. Promotes the agent through every zone, each in a real OpenShell sandbox with the zone's compiled policy:
   G0 validate, G1 quality + safety evals, G2 policy diff, G3 shadow replay against prod, G4 canary.

Check: the last lines show the agent in `prod`; `agentctl --platform config/platform-kind.yaml status examples/package-advisor/agent.yaml` lists every gate PASS; evidence is in `evidence/package-advisor/`.

Just the base image: `make base-image` (prints `agent-info`: uid 1500, tools, SDK versions).
Just the platform + suite: `cd ~/labs/openshell-eks-lab && make install && make poc && make e2e`.

Free the laptop before step 2: `make sbx-down`.

## 2. CNCF Agent Substrate v1.0.0 (~25 min, first run builds images)

Upstream Agent Substrate v1.0.0 installs with its own installer (`ate-setup`), not a Helm chart. The lab wraps it.
(kagent publishes a separate Substrate Helm chart, 0.0.x line. It is a different distribution from the pinned v1.0.0, so the POC does not use it.)

```bash
cd ~/labs/agent-substrate-lab
make install && make test
make poc        # kind + local registry, Substrate from the pinned SHA, memory-agent WorkerPool + ActorTemplate
make e2e        # the 8 SUB checks against the memory agent
```

Check: `evals/results/<date>-kind/summary.md` shows 8/8 and resume p95.
Tear down: `make poc-down`.

## 3. vLLM on Kubernetes, CPU and GPU (Helm chart `charts/vllm`)

```bash
cd ~/labs/inference-lab
python3 -m venv .venv && . .venv/bin/activate && pip install -e '.[dev]'
kind create cluster --name inflab
make vllm-cpu            # Intel/AMD
make vllm-cpu ARM=1      # Apple silicon: first run `docker manifest inspect vllm/vllm-openai-cpu:v0.32.0-arm64`
make vllm-test           # helm test: /v1/models, one chat completion, /metrics
make vllm-bench          # 20 trace requests, TTFT/TPOT vs SLO in /tmp/bench-vllm-cpu.json
```

GPU, on a cluster with NVIDIA nodes (your sbx cluster, kube context set):

```bash
make vllm-gpu && make vllm-test REL=vllm-gpu && make vllm-bench REL=vllm-gpu
```

CPU vs GPU: compare `/tmp/bench-vllm-cpu.json` and `/tmp/bench-vllm-gpu.json` (same smoke model, same trace).
Details and knobs: inference-lab `docs/VLLM-K8S.md`.

## 4. Moving from laptop to the sbx Kubernetes cluster

| Piece | Laptop (kind) | sbx cluster |
|---|---|---|
| OpenShell | `make poc` (values-kind: plaintext, port-forward) | `TARGET=eks bash e2e/up.sh` in openshell-eks-lab (values-eks: TLS + mTLS client bundle). Needs a CNI that enforces egress NetworkPolicy. |
| Substrate | `make poc` | `infra/eks/install.sh` (SubstrateInstall from release images, S3 snapshot bucket) |
| Promotion | `config/platform-kind.yaml` | `config/platform.yaml` (enforces image digests in prod zones) |
| agent-base | `agent-base:dev` | `ghcr.io/sai337/agent-base@sha256:...` (pushed by CI from main) |
| vLLM | `make vllm-cpu` | `make vllm-gpu` (or both) |

## If something fails

| Symptom | Fix |
|---|---|
| kind nodes NotReady after Calico | Docker needs more CPU/RAM; `make sbx-down` and retry |
| OpenShell sandbox never ready | `kubectl -n openshell logs statefulset/openshell --tail=200`; check the port-forward in `.work/port-forward.log` |
| Substrate template snapshot times out | first run is slow (ko builds); re-run `make poc`, it is idempotent |
| vLLM pod OOMKilled | lower `cpu.kvCacheSpaceGiB` or raise Docker memory |
| vLLM `get_mempolicy: Operation not permitted` | expected warning without NUMA; the chart already adds SYS_NICE |
