# Tasks (Kiro executes in order; Claude adds the next phase's tasks when its code is merged)

## Phase 0: laptop POC on kind (no cloud cost)

Read docs/KIRO-CONTEXT.md first. `bash scripts/phase0.sh` runs 0.1-0.7 in order, keeps every log in `.work/phase0-<date>/`
and writes the 0.8 report skeleton; `STEPS="0.4 0.4z"` re-runs single steps.

- [ ] 0.1 Check tools: `docker info`, `kind version`, `kubectl version --client`, `helm version`, `go version` (>= 1.24), `python3 --version` (>= 3.12), `envsubst --version`. Docker Desktop has >= 8 CPU and 16 GB RAM. Record versions in the report.
- [ ] 0.2 Clone the four repos into ~/labs (docs/LAPTOP-RUNBOOK.md section 0).
- [ ] 0.3 agent-base: in agent-promotion-lab `make base-image`. Check: output shows `user: 1500:1500` and no `MISSING`.
- [ ] 0.4 OpenShell + promotion: `make sbx-promote`. Check: 18-case suite passes and `PYTHONPATH=app python3 -m agentctl.cli --platform config/platform-kind.yaml status examples/package-advisor/agent.yaml` shows G0, G1-quality, G1-safety, G2, G3, G4 PASS. Save the status output in the report. Leave the cluster up for 0.4z.
- [ ] 0.4z Zone guardrails: right after 0.4, on the same cluster, `bash e2e/zone-smoke.sh`. Check: Z1-Z8 all PASS (`.work/zone-smoke/summary.md`); paste the table in the report. Then `make sbx-down`.
- [ ] 0.5 Substrate: in agent-substrate-lab `make install && make test && make poc && make e2e`. Check: summary shows 8/8 and resume p95. Then `make poc-down`.
- [ ] 0.6 vLLM CPU: in inference-lab `kind create cluster --name inflab`, `make vllm-cpu` (Apple silicon: `make vllm-cpu ARM=1`), `make vllm-test`, `make vllm-bench`. Check: helm test prints `smoke OK`; record TTFT/TPOT from /tmp/bench-vllm-cpu.json.
- [ ] 0.7 vLLM GPU (only if a GPU cluster context is available): `make vllm-gpu`, `make vllm-test REL=vllm-gpu`, `make vllm-bench REL=vllm-gpu`. Record the same numbers side by side with CPU.
- [ ] 0.8 Write docs/runs/<date>-phase0-laptop.md, open the PR, stop.

## Phase 1: platform code (Claude builds; Kiro only re-runs Phase 0 checks when asked)

## Phase 2: non-prod EKS with the security baseline (tasks added when Phase 1 merges)

## Phase 3: battle tests, staging and canary (tasks added when Phase 2 passes)

## Phase 4: prod cluster and first promotion (tasks added when Phase 3 passes)
