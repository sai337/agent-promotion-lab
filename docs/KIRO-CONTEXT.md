# Kiro context: the agent sandbox (sbx) platform

Read this first. It covers what we are building, why we are building it, where everything lives, the exact
order to run things in, and what each run must capture. If this file and another doc disagree, this file
wins for *how to run*. `docs/PLATFORM-PLAN.md` wins for *what to build*. Rules are in `.kiro/steering/`.

Last updated: 2026-12-06 by Claude (architect). Kiro does not edit this file. If you think something here
is wrong, say so in a run report.

---

## 1. Mission in one paragraph

We are building an enterprise sandbox platform for AI agents on Kubernetes. An agent first runs in
**sbx**, a zone where it is fenced off: no internet, no cloud metadata, no Kubernetes API, and no
provider keys. Its only ways out are the **AI gateway**, which carries every LLM and MCP call. The governed browser (the Webvoy broker) is
reached as an MCP tool through that gateway. In sbx it is attacked with hostile-agent, prompt-injection and chaos
tests. If it passes, it is promoted through staging, canary and prod, with gates G0 to G5 and
evidence at each step. There are two runtimes. **NVIDIA OpenShell**, running on the Kubernetes
**Agent Sandbox** CRDs, handles per-request policy and single tasks. **CNCF Agent Substrate** handles
long-horizon agents that suspend and resume. Everything must be provable by scripts, and every
result is committed as a report.

## 2. What every run must capture (the point of your work)

| Capture | Where it comes from | Why we want it |
|---|---|---|
| Pass/fail per check, with exact commands | `scripts/phase0.sh` report, suite `summary.md` | proves the sandbox holds |
| OpenShell hostile-agent suite score (18 cases, gate PASS/FAIL, blockers) | `evals/results/*/summary.md` in openshell-eks-lab | headline security number |
| Zone guardrail smoke (Z1-Z8) | `.work/zone-smoke/summary.md` | proves default-deny + gateway-only egress |
| Promotion gates G0-G4 and "may enter prod" | `agentctl status ...` | proves the sbx-to-prod path |
| Substrate SUB checks (8) and resume p95 | agent-substrate-lab `evals/results/*/summary.md` | long-horizon runtime readiness |
| vLLM TTFT / TPOT (CPU, and GPU if available) | `/tmp/bench-vllm-*.json` | self-hosted model option behind the gateway |
| Versions of every tool and repo SHA | step 0.1 / 0.2 logs | runs must be reproducible |
| Last 30 lines of any failing output plus your one-line diagnosis | report | lets Claude fix it without re-running |
| Infra error vs real failure, called out separately | suite statuses `error` vs `fail` | "it didn't run" must never look like "it was blocked" |

Later phases add the agent KPIs from `docs/PLATFORM-PLAN.md` section 6. These are task success,
policy denies (expected vs unexpected), prompt-injection resistance, tokens and $ per task, p95
latency, loop detections, egress denies and resume failures.

## 3. Repos (clone side by side in `~/labs`)

| Repo | What it is | Status 2026-12-06 |
|---|---|---|
| `agent-promotion-lab` (this) | umbrella: plan, Kiro spec, agentctl (gates G0-G5), agent-base image, **sbx-zone Helm chart**, Phase 0 runner | built; nightly promote-kind green except 1 night |
| `openshell-eks-lab` | OpenShell + Agent Sandbox install (kind and EKS Terraform), policy lint, 18-case suite | built; kind 18/18 proven; nightly flake fixed in PR #2 (gateway port-forward); **EKS never run** |
| `agent-substrate-lab` | Agent Substrate v1.0.0 install, memory-agent actor, 8 SUB checks | built; nightly green |
| `inference-lab` | vLLM Helm chart (CPU/GPU) and bench | built |
| `webvoy` | becomes the Webvoy browser broker (`docs/BROWSER-GOVERNANCE.md`) | separate repo; broker build is Phase 1 |

Pinned versions: `openshell-eks-lab/versions.env`. These are OpenShell v0.1.9, chart 0.1.9, Agent
Sandbox v1.0.3 and Calico v3.30.3. Don't bump anything unless a task says so.

## 4. Architecture you are testing

```
 laptop (Kiro) ── kind POC ──► PR + report
                                  │
 EKS non-prod:  zone sbx / staging (namespaces, sbx-zone chart each)
   agent pod ──► AI gateway (tools ns) ──► LLM providers / vLLM
                      └── MCP browser.* ──► Webvoy broker ──► browser pod/context ──► egress proxy ──► allow-listed web
            ╳    internet, metadata, kube API, broker directly, other zones  (default deny)
 EKS prod:      zone canary / prod, same pattern, digests pinned
 Every call ─► OTel traces + gateway audit log tagged agent, zone, version
```

Each zone gets its guardrails from two layers, and **both** must hold:
1. **Runtime policy.** OpenShell's L7 proxy, or Substrate's EgressPolicy, checks host, port,
   binary, method and path.
2. **The zone baseline** (`charts/sbx-zone`). This is a default-deny NetworkPolicy that allows only
   DNS and the AI gateway (namespace `tools`, port 8080). The browser broker is **not** reachable
   directly (design D9). It also enforces Pod Security "restricted", a
   ResourceQuota and a LimitRange, and creates one ServiceAccount per agent with no auto-mounted
   API token.

## 5. Phase 0: run it now (laptop, kind, no cloud cost)

Prereqs: Docker Desktop with at least 8 CPU, 16 GB RAM and 60 GB disk. You also need kind, kubectl,
helm, Go 1.24 or later, Python 3.12 or later, and envsubst.

```bash
mkdir -p ~/labs && cd ~/labs
git clone https://github.com/sai337/agent-promotion-lab && cd agent-promotion-lab
python3 -m venv .venv && . .venv/bin/activate && pip install -e '.[test]'
bash scripts/phase0.sh            # all steps; or STEPS="0.1 0.3" bash scripts/phase0.sh
```

| Step | What runs | Passes when |
|---|---|---|
| 0.1 | tool versions, Docker resources | Docker has 8 or more CPUs and 16 GB or more RAM, and every tool prints a version |
| 0.2 | clones the 4 repos into `$LABS` | each prints a SHA |
| 0.3 | `make base-image` | prints `user: 1500:1500`, no `MISSING` |
| 0.4 | `make sbx-promote` (OpenShell platform, 18-case suite, promotion through every zone) | suite gate PASS 18/18; status lists G0, G1-quality, G1-safety, G2, G3 and G4 as PASS; "may enter prod: yes" |
| 0.4z | `e2e/zone-smoke.sh` on the same cluster | Z1-Z8 all PASS (gateway allowed; broker directly, internet, metadata, kube API and wrong port denied; no token; privileged pod refused) |
| 0.5 | Substrate `make install test poc e2e` | 8/8 SUB checks; resume p95 recorded |
| 0.6 | vLLM CPU `make vllm-cpu vllm-test vllm-bench` | helm test `smoke OK`; TTFT/TPOT recorded |
| 0.7 | vLLM GPU (only with `GPU_CONTEXT=<kube context>`) | same numbers as 0.6, side by side |

When it finishes, open `docs/runs/<date>-phase0-laptop.md`. Fill in "What broke and the smallest
fix", tick the boxes in `.kiro/specs/agent-platform-e2e/tasks.md` for the steps that passed, commit
on `run/<date>-phase0-laptop`, and open a PR. Then stop and wait for review.

Run one kind cluster at a time. The script tears down the OpenShell cluster before Substrate starts.

## 6. How to judge a failure (decision rules)

- **`error` is not `fail`.** `error` means the command never ran (gateway transport, sandbox not
  ready). Re-run that step **once**. If it errors again, report it as infrastructure and include
  `.work/port-forward.log` and the gateway logs (`kubectl -n openshell logs statefulset/openshell --tail=200`).
- **`fail` is a real result.** Something got through that should have been blocked, or a gate
  failed. Do not re-run to get a green. Report it exactly as it is.
- **Never** weaken a policy, a threshold, a NetworkPolicy or a Pod Security level to get a pass.
  Never add an allow rule or skip a case.
- A step that fails because of your laptop (out of disk, Docker resources) is a laptop issue.
  Fix it, re-run, and mention it in the report.
- Stop and ask the owner before anything that costs money, anything public, or any promotion PR
  merge.

## 7. Phases after Phase 0 (tasks appear in tasks.md when each phase's code is merged)

| Phase | Who | You will | Exit criteria |
|---|---|---|---|
| 1. Platform code | Claude builds | re-run Phase 0 checks when asked; run new kind suites (gateway, browser, Kyverno, OTel) | CI green on kind for each piece |
| 2. Non-prod EKS | owner approves spend; Kiro runs | `make eks-up` in openshell-eks-lab, then `eks-test`, then install the zone chart per zone, then destroy | `docs/PLATFORM-PLAN.md` section 5 items 1-7 all pass, written to `docs/runs/<date>-sbx-proof.md` |
| 3. Battle tests | Kiro runs, Claude reviews | prompt injection through the browser, credential theft, chaos, 50-agent load, cost runaway, 24 h soak | gates G1-G3 pass with evidence |
| 4. Prod | owner approves the PR | promote with `config/platform.yaml` (digests pinned) | G4 (and G5 for long-horizon) pass; dashboards live |

Spend rule: ask before creating anything billable. Destroy non-prod clusters when a phase ends.

## 8. AI gateway: what is already decided

- Agents **never** hold provider keys. Each agent has its own ServiceAccount (created by the zone
  chart). It presents a projected token with audience `ai-gateway` and a short TTL. The gateway
  validates the token and injects the real credential from Secrets Manager.
- The zone NetworkPolicy allows egress only to the gateway pods (namespace `tools`, label
  `app.kubernetes.io/name: ai-gateway`, port 8080). So there is no route to a provider except
  through the gateway. Test Z1 proves the gateway path is open. Z3 and Z4 prove the other paths
  are closed.
- SDKs are pointed at the gateway with environment variables, for example
  `ANTHROPIC_BASE_URL=http://ai-gateway.tools.svc:8080`. Agents use only model names from
  `modelAllowList` in `config/platform.yaml`.
- Every call is logged with `agent`, `zone` and `version`, and the kill switch works by revoking
  the SA binding (under 30 s).
- How it connects to the owner's existing AI gateway, and to agents on AgentCore and Vertex AI, is
  covered in `docs/BROWSER-GOVERNANCE.md` section 6. If the company gateway is a different product,
  only the chart values change.

## 9. Browser and AI-gateway governance

The design is in **`docs/BROWSER-GOVERNANCE.md`** (decisions D1-D10). The short version:

- **D1:** there is one central browser *service* (the Webvoy broker), but never one shared browser.
  Each agent session gets its own browser.
- **D2:** in sbx, each session gets its own browser context. In staging and up, each session gets
  its own browser pod (an Agent Sandbox `SandboxClaim` from a warm pool, under gVisor), destroyed
  when the session ends.
- **D3 and D4:** a session is bound to the agent's token. Every event is stamped with `agent_id`,
  `zone`, `run_id`, `session_id` and `trace_id`, and recorded to our own S3 bucket.
- **D5 and D9:** web traffic goes only through the egress proxy, with a per-agent domain allow-list.
  LLM and MCP traffic goes only through the AI gateway, and both carry the same identity.
- **D6 to D8:** agents never see web credentials (the broker fills them in). Risky actions need a
  human's approval. There are three kill switches (session, agent, global), each under 30 s.
- An agent declares its browser policy in the `browser:` block of `agent.yaml` (section 5 of that
  doc), and `agentctl` compiles it.

What Kiro proves, once Phase 1 builds the broker: acceptance checks **BR-1 to BR-9** and **GW-1 to
GW-2** (section 9 of that doc). Results go to `docs/runs/<date>-browser-proof.md`, with one row per
browser session: agent id, run id, zone, domains visited, blocked attempts, duration and outcome.
Until those tasks appear in `tasks.md`, don't deploy a browser service or change gateway wiring.
The zone chart already gives agents gateway-only egress, and Z1, Z2 and Z3 prove it today with
stand-ins.

## 10. Why a separate sbx when AgentCore and Vertex AI already have dev-to-prod

See **`docs/WHY-SBX.md`** (decisions S1-S5). sbx is the cross-runtime promotion gate and the place
where untrusted agents run. It doesn't replace the managed runtimes' own lower environments. Kiro
doesn't need this doc to run tests, but the evidence you capture (hostile-agent scores, zone
guardrails, per-agent gateway audit) is what justifies sbx, or shows it isn't needed, so report it
plainly.

## 11. Report template (if you write one by hand)

```markdown
# <Phase> <name>, <date>
Commands run: (exact, in order)
| Check | Result | Number |
Key numbers: suite x/18 gate PASS|FAIL · zone Z1-Z8 · gates G0..G4 · SUB x/8, resume p95 · TTFT/TPOT
Errors vs failures: (list separately)
Last 30 lines of each failure:
What broke and the smallest fix:
Versions / SHAs:
```

Never put secrets, tokens, account IDs, kubeconfigs, IPs or employer names in reports. The
Phase 0 script redacts 12-digit numbers, but check before you commit.
