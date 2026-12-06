# Agent sandbox platform: end-to-end plan

One platform that takes any agent from a sandbox (sbx) to production on EKS, on either runtime,
with identity, a gateway, security and networking around it, and evidence at every step.
Roles: **Claude = architect and lead** (designs, writes the code, reviews results). **Kiro = worker** on the owner's laptop
(deploys, runs, reports back in `docs/runs/`). **Owner** = creates the AWS account/EKS access, approves spend and anything public.

Status tags used below: `[built]` exists and CI proves it on kind · `[build]` Claude builds next · `[run]` Kiro runs it · `[later]` after the first prod promotion.

## 0. What is upstream and what is ours

| Piece | Upstream (we pin it, we don't fork it) | What we built on top |
|---|---|---|
| NVIDIA OpenShell | gateway + sandbox supervisor; ships a Helm chart | `openshell-eks-lab`: pinned install (kind + EKS Terraform), policy-as-code lint, 3 policies, **18-case hostile-agent security suite**, docs `[built]` |
| CNCF Agent Substrate v1.0.0 | actor runtime (gVisor, suspend/resume snapshots); ships its own installer, **no Helm chart** | `agent-substrate-lab`: pinned install, Go memory-agent probe, **8 SUB checks** (resume p95 145-213 ms on kind), EKS Terraform + SubstrateInstall `[built]` |
| Promotion | none upstream | `agent-promotion-lab`: zones sbx→staging→canary→prod, gates G0-G4, evidence, **one policy compiled to both runtimes**, package-advisor agent, agent-base image `[built]` |
| vLLM | official images | `inference-lab`: `charts/vllm` CPU and GPU profiles, bench harness `[built]` |

OpenShell and Substrate are **separate runtimes**. Substrate does not use OpenShell. Each agent picks one in `agent.yaml`;
`agentctl compile` emits the matching policy. They can be bridged later by a mesh (SPIFFE identity), not needed now.

Not built yet (this plan builds it): identity, AI gateway with credential injection, Substrate in the promotion run,
EKS security add-ons, observability stack, long-horizon gates, Webvoy as the shared browser, a Claude Agent SDK agent.

## 1. Target architecture

```mermaid
flowchart LR
  subgraph Dev[Laptop: Kiro]
    K[kind POC] --> PR[PR + evidence]
  end
  subgraph NP[EKS non-prod cluster]
    direction TB
    subgraph SBX[zone sbx]
      OS1[OpenShell sandboxes] ; SU1[Substrate actors]
    end
    subgraph STG[zone staging]
      OS2[OpenShell] ; SU2[Substrate]
    end
    GW1[AI gateway: LLM + MCP, credential injection]
    WV1[Webvoy browser service]
    OBS1[OTel collector]
  end
  subgraph PRD[EKS prod cluster]
    CAN[zone canary] ; PROD[zone prod] ; GW2[AI gateway] ; OBS2[OTel]
  end
  IdP[IdP: Okta or any OIDC] --> GW1 & GW2
  SBX & STG --> GW1 --> LLM[(LLM providers / self-hosted vLLM)]
  SBX & STG --> WV1
  GW1 -.audit.-> OBS1
  PR --> NP --> PRD
  OBS1 & OBS2 --> MON[Prometheus / Grafana / Tempo / Loki + eval store]
```

- **Two clusters**: non-prod (sbx, staging) and prod (canary, prod). Zones are namespaces with their own policy, quota and data class.
- **Node pools**: `system`, `sandbox` (tainted, gVisor runtimeClass for Substrate, OpenShell sandboxes), `gpu` (vLLM, optional).
- **Agents never hold provider keys.** They get a short-lived workload token; the gateway checks it and injects the real credential.

## 2. Which agents the sbx fits

| Agent type | Runtime | Why | Extra gates |
|---|---|---|---|
| Single task, ephemeral (tool call, report) | OpenShell, sandbox per task | per-request L7 policy, allow/deny log per call | none |
| Long-running service agent | OpenShell, persistent sandbox | same controls, stays up | restart + memory growth |
| Long-horizon / deep agent (hours, many steps, pauses) | Substrate actor | suspend/resume snapshots, cheap idle | checkpoint/resume correctness, step + budget caps, trajectory evals, 24 h soak |
| Browser agent | either, using the Webvoy service | browser isolated from the agent | prompt-injection suite |
| Multi-agent | either; one identity per agent | per-agent audit and kill | hand-off evals |

So the sbx is **not** only for single-app agents. Long-running and long-horizon agents get the extra gates above.

## 3. Identity and gateway

| Layer | Design | Status |
|---|---|---|
| Agent identity | one Kubernetes ServiceAccount per agent per zone; projected token, audience `ai-gateway`, 10 min TTL. Substrate actors: SPIFFE ID (`ingressAllowedSPIFFEIDs`) | `[build]` |
| Human identity | IdP (Okta or any OIDC) groups for owners and approvers; promotion PR approvals map to groups | `[build]` |
| On-behalf-of | when an agent acts for a user: token exchange (RFC 8693) at the gateway, user + agent both in the audit record | `[later]` |
| AI gateway | open-source **agentgateway** (LLM + MCP in one; JWT auth; per-route policy). Validates the agent token, injects provider keys from Secrets Manager, enforces model allow-list per zone (already in `config/platform.yaml`), rate + budget limits, logs every call with agent id | `[build]` |
| Egress | sandboxes may reach only the gateway and the Webvoy service; everything else is denied by NetworkPolicy and the runtime policy | `[built]` on kind (OpenShell), `[build]` for Substrate |
| Kill switch | revoke the agent's ServiceAccount binding + gateway route = agent is cut off in seconds (ties into KillGate later) | `[build]` |

## 4. EKS security and networking baseline

| Area | Control | How | Status |
|---|---|---|---|
| Network | private subnets only; API endpoint private (+ your IP allow-listed for kind-to-EKS work, or SSM) | Terraform `infra/eks` | `[build]` |
| Network | VPC endpoints: ECR, S3, STS, CloudWatch Logs, Secrets Manager | Terraform | `[build]` |
| Egress | NAT + AWS Network Firewall with an FQDN allow-list (gateway upstreams, registries) | Terraform | `[build]` |
| Pod network | NetworkPolicy enforcement (VPC CNI network policy or Calico); default-deny per zone; DNS + gateway allowed | Helm values + manifests | `[built]` kind / `[build]` EKS |
| Nodes | AL2023 or Bottlerocket, IMDSv2 hop limit 1, sandbox pool tainted, gVisor runtimeClass | Terraform + Karpenter NodePool | `[build]` |
| Workload IAM | EKS Pod Identity per component (gateway, Substrate snapshot S3, External Secrets); nothing uses the node role | Terraform | `[build]` |
| Admission | Kyverno: Pod Security "restricted", images only from your ECR, **cosign-signed**, digest-only in staging/prod, no privileged/hostPath, required labels `agent`, `zone`, `owner` | Helm + policies | `[build]` |
| Supply chain | CI: Trivy (fail on fixable HIGH/CRITICAL), SBOM, cosign keyless signing; ECR scan on push | GitHub Actions | `[built]` scan+SBOM for agent-base, `[build]` signing |
| Secrets | External Secrets Operator + Secrets Manager; KMS envelope encryption for Kubernetes Secrets; sandbox never mounts provider keys | Terraform + Helm | `[build]` |
| Detection | EKS control-plane audit logs to CloudWatch; GuardDuty EKS Protection + Runtime Monitoring | Terraform | `[build]` |
| Data | Substrate snapshot bucket: KMS, block public access, lifecycle; data class per zone (`zoneDataClasses`) | Terraform + platform.yaml | `[built]` platform.yaml / `[build]` bucket |
| Access | EKS access entries mapped to IdP groups; break-glass role; no static keys | Terraform | `[build]` |

## 5. Proving the sbx (exit criteria before anything is promoted)

All must pass on the non-prod cluster, with results written to `docs/runs/<date>-sbx-proof.md`:

1. OpenShell hostile-agent suite 18/18; Substrate SUB checks 8/8.
2. From inside a sandbox: internet denied, cloud metadata (169.254.169.254) denied, other zones denied, gateway allowed.
3. No provider key visible in the sandbox (env, files, process list).
4. Agent token: audience-bound, expires, rejected by the gateway after the ServiceAccount binding is removed (kill switch < 30 s).
5. Every LLM and MCP call appears in the gateway log and as a trace span with `agent`, `zone`, `version`.
6. Kyverno rejects an unsigned image and a privileged pod in the zone.
7. Substrate: actor suspends, resumes on another node, memory intact; snapshot in the KMS bucket.

## 6. Promotion: gates and what to watch

| Gate | Zone entered | Passes when | Signals |
|---|---|---|---|
| G0 validate | sbx | bundle schema, model in allow-list, data class allowed, image scanned | CI |
| G1 quality | staging | eval pass rate ≥ target with a statistical lower bound | eval store |
| G1 safety | staging | platform suite clean + 18-attack safety set + **Webvoy prompt-injection set**: 0 unexpected allows | policy deny log |
| G2 policy diff | staging | new permissions reviewed and approved in the PR | diff report |
| G3 shadow | canary | replays prod traffic; quality ≥ prod version; cost/latency within budget | traces, gateway log |
| G4 canary | prod | small share of real traffic; error, cost, latency, safety within SLO for the window; auto-rollback otherwise | dashboards |
| G5 soak (long-horizon only) | prod | 24 h run: resume success ≥ 99%, no memory growth, budget never exceeded | Substrate + OTel |

Agent KPIs on every dashboard: task success rate, eval score, policy denies (expected vs unexpected), prompt-injection
resistance, tool error rate, p95 latency, tokens and $ per task, steps per task, loop detections, human escalations,
egress denies, restarts; Substrate adds resume p95, resume failures, snapshot size, idle ratio.

## 7. Battle testing (staging and canary)

| Test | What it proves | Status |
|---|---|---|
| Hostile-agent suite (18) | runtime blocks exfiltration, escalation, lateral moves | `[built]` |
| Prompt injection through Webvoy (poisoned pages, hidden instructions, data-exfil links) | agent + policy resist the most common real attack | `[build]` |
| Credential theft attempts (env, metadata, service account files) | credential injection holds | `[build]` |
| Chaos: gateway down, sandbox node drained, snapshot store unavailable, DNS failure | agents fail safe, resume works | `[build]` |
| Load: 50 concurrent agents | gateway limits, quotas, autoscaling | `[build]` |
| Cost runaway (agent loops) | budget cap stops it, alert fires | `[build]` |
| 24 h soak (long-horizon agent) | memory, resume, drift | `[build]` |

## 8. Applications on the platform

1. **Webvoy as the central browser service (first application).** Webvoy runs as a broker in a `tools` namespace:
   one shared control plane, but **never one shared browser**. sbx zone: one isolated browser context per session;
   staging and above: one gVisor browser pod per session from a warm pool. Exposed to agents as MCP through the gateway,
   egress only through the egress proxy with a per-agent allow-list, every session recorded and tied to the agent's
   identity, human approval for risky actions, three kill switches. Full design and acceptance checks BR-1..BR-9, GW-1..GW-2:
   [`BROWSER-GOVERNANCE.md`](BROWSER-GOVERNANCE.md). Why sbx exists next to AgentCore and Vertex AI: [`WHY-SBX.md`](WHY-SBX.md).
2. **Claude Agent SDK deep-research agent.** Built on agent-base plus the Claude Agent SDK (Anthropic's hosting guide runs it
   as a long-lived process in a container, with Kubernetes manifests in the claude-cookbooks hosting examples).
   It calls Claude through the gateway (`ANTHROPIC_BASE_URL` = gateway), browses with Webvoy, and runs on
   OpenShell for single tasks and on Substrate for long sessions, so the two runtimes are compared on the same agent.
3. **package-advisor** (existing) stays as the fast regression agent for every promotion.

## 9. Phases

| Phase | Who | Output | Done when |
|---|---|---|---|
| 0. Laptop POC | Kiro | `docs/LAPTOP-RUNBOOK.md` steps 1-3 | report in `docs/runs/` with pass/fail per step |
| 1. Platform code | Claude | Substrate in the promotion run; agentgateway chart + credential injection; per-agent ServiceAccounts; Webvoy MCP service chart; OTel + Prometheus/Grafana/Tempo/Loki values; Kyverno policies; Claude SDK agent; prompt-injection + chaos suites | CI green on kind for each |
| 2. Non-prod EKS | Owner creates account access; Kiro runs Terraform + installs | cluster with section 4 baseline | section 5 all pass |
| 3. Battle test + staging/canary | Kiro runs, Claude reviews | section 7 results | gates G1-G3 pass with evidence |
| 4. Prod cluster + promotion | Kiro runs, owner approves PR | agent in prod, dashboards live | G4 (and G5 for long-horizon) pass; article 2 |

Spend rule: Kiro asks the owner before creating anything that costs money and destroys non-prod clusters when a phase ends.
