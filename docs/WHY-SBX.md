# Why sbx, when we already have AgentCore and Vertex AI?

Status: **decided (v1, 2026-12-06)**. Companion: [`BROWSER-GOVERNANCE.md`](BROWSER-GOVERNANCE.md).

## The short answer

**If sbx is "one more place to run agents in dev", it does not earn its place.** AgentCore and Google's Agent Platform
(the evolution of Vertex AI) already give each team an isolated runtime, a browser, identity, a gateway, policy and traces,
with their own dev-to-prod. Teams should keep using them as their lower environments.

**sbx earns its place as two things the managed platforms do not give us:**

1. **The promotion control plane across all runtimes.** One `agent.yaml`, one policy compiled per runtime, one eval and
   red-team gate set (G0–G5), one evidence trail, one dashboard, whether the agent runs on AgentCore, Agent Platform, or our EKS.
   Each cloud governs its own agents well; none governs the others' agents, and none enforces *our* promotion gates.
2. **The hostile and untrusted-agent runtime.** A place on our EKS for agents that cannot or should not go on a managed
   runtime yet: third-party and open-source agents (Claude Code, OpenClaw-style agents, unvetted MCP servers), agents on
   self-hosted models (vLLM), long-horizon agents that need suspend/resume (Substrate), and our own red-team runs, where
   we need control of kernel isolation, network, and full packet/egress logs.

Everything else (a dev environment for an AgentCore agent, a staging for a Vertex agent) stays on the managed platform.

## What each one already gives you (2026)

| Capability | AWS AgentCore | Google Agent Platform (ex-Vertex AI) | Microsoft (Foundry + Agent 365 + Entra) | sbx |
|---|---|---|---|---|
| Isolated runtime | Runtime: session isolation (microVM per AWS) | Agent Engine + Agent Sandbox (gVisor) | Foundry Agent Service | OpenShell / Substrate on EKS, gVisor |
| Browser | AgentCore Browser: live view, recording to your S3, proxies, profiles | Computer Use model + sandbox; no built-in domain allow-list | not a focus in public docs | Webvoy broker, pod per session (design) |
| Agent identity | AgentCore Identity (workload identity, OAuth outbound) | Agent Identity (unique cryptographic ID) | Entra Agent ID, Conditional Access | k8s SA token / SPIFFE |
| Gateway | AgentCore Gateway (tools/MCP) | Agent Gateway + Model Armor | Global Secure Access MCP firewall (preview) | agentgateway (LLM + MCP) |
| Policy | AgentCore Policy (Cedar) | authorization policies via Agent Identity | Conditional Access, Intune, Purview DLP | one `agent.yaml` → OpenShell/Substrate policy |
| Registry / inventory | per account | Agent Registry | **Agent 365 registry, includes non-Microsoft agents** | agent bundles in git |
| Evals | AgentCore Evaluations | Agent Platform evaluation | Foundry evaluation | eval store + gates |
| Cross-cloud promotion gates with evidence | no | no | partial (inventory and identity, not promotion gates) | **yes, this is the point** |
| Self-hosted models, own kernel/network control | no | no | no | yes |

Sources: see [`BROWSER-GOVERNANCE.md` §7 and Sources](BROWSER-GOVERNANCE.md#sources). AWS's microVM statement applies to AgentCore Runtime;
the per-session mechanism of AgentCore Browser is not stated in what we reviewed.

## Pros and cons, honestly

**For sbx**
- One gate set and one evidence format for every agent, so a risk review does not depend on which cloud a team chose.
- Lets us test hostile and third-party agents with controls we own (kernel isolation, egress logs, credential injection), and red-team without a provider's acceptable-use limits on our test setup.
- Self-hosted inference and data that must stay in our VPC.
- Exit option: the same agent bundle can move between runtimes, which keeps vendor pricing honest.
- The browser design (recordings in our bucket, per-agent identity) works the same for all runtimes.

**Against sbx**
- A platform team has to run it: EKS, OpenShell, Substrate, gateway, broker, observability. Managed platforms do this for you.
- **Testing on sbx does not prove behaviour on AgentCore or Vertex.** If the agent ships on AgentCore, its staging must be on AgentCore. sbx gates the agent bundle and the behaviour; the managed runtime's own staging still runs.
- The managed platforms move fast (AgentCore Policy, Browser proxies, Google Agent Gateway and Registry, Agent 365's cross-platform registry all shipped in 2025-26). Some of what sbx builds will become a feature someone else ships. Microsoft's Agent 365 is the closest to our "control plane" role.
- Two paths for teams to learn unless the onboarding is one command.

## How Google, Amazon and Microsoft approach it

- **Amazon**: modular primitives (Runtime, Browser, Code Interpreter, Gateway, Identity, Policy, Observability, Evaluations). Each service is per account; governance across accounts is your job (Organizations, Control Tower).
- **Google**: one platform: Vertex AI services now ship through Gemini Enterprise Agent Platform with Agent Identity, Gateway, Registry, Sandbox and Observability built in. Strong inside Google Cloud; GKE Agent Sandbox (the open-source `kubernetes-sigs/agent-sandbox` we use) is Google's answer for self-hosted.
- **Microsoft**: lead with the control plane, not the runtime. Agent 365 + Entra Agent ID register and govern agents from Microsoft *and* other platforms, with network controls through Global Secure Access.

Pattern: every vendor is converging on per-agent identity + central gateway + registry + isolated sandbox + traces. The
gap none of them fills for a multi-cloud enterprise is **one promotion policy and evidence trail across clouds and self-hosted**, which is what sbx is.

## Three enterprise use cases

Assumption: "bots" means bot and assistant platforms the company buys (Microsoft Copilot Studio, Amazon Lex, Slack or Teams bots), grouped with Amazon Quick agents because they are SaaS: they run in the vendor's cloud, not ours.

| Use case | Can it run *in* sbx? | What sbx does for it | Fit |
|---|---|---|---|
| 1. App agents (customer- or employee-facing agents built by product teams) | Yes, if built in-house; or they stay on AgentCore / Agent Platform | Promotion gate (G0-G5), red-team, browser, gateway | Strong for agents not tied to one cloud; gate-only for agents already on AgentCore/Vertex |
| 2. Development agents (Kiro, Claude Code, Claude Agent SDK) | Yes. Kiro CLI and Claude Code run headless in a container; Claude Managed Agents can run tool execution on a self-hosted sandbox | Gives each coding agent a per-task sandbox on our network with our egress rules, secrets injection and audit | **Strongest case** |
| 3. SaaS agents (Amazon Quick agents, bot platforms) | No. The agent loop runs in the vendor's service | Governs what they *touch*: their MCP tools and browser actions are served from sbx through the gateway | Partial: tool and data plane only |

### 1. App agents

*Scenario:* a claims team builds a document-triage agent on the Claude Agent SDK and a vendor ships a support agent as a container. Neither belongs to an AgentCore or Vertex project. Both enter sbx, pass schema, evals, the 18-attack suite and the Webvoy prompt-injection set, then promote to EKS prod. A third team's agent, already on AgentCore, runs the same G0-G2 gate in CI from its bundle and then promotes on AgentCore as before.

*Why Agent Sandbox / Substrate here:* `kubernetes-sigs/agent-sandbox` gives a standard, vendor-neutral object for "one isolated, stateful pod per agent or session" with warm pools and gVisor/Kata, on any Kubernetes. Substrate adds suspend/resume for long-horizon agents (hours, pauses for humans) so idle agents cost little. *Where it loses:* for an agent already happy on AgentCore Runtime, moving it buys nothing; keep it there and use sbx only as the gate.

### 2. Development agents (Kiro, Claude Code, Claude Agent SDK)

*Facts:* Kiro's autonomous agent and cloud sessions run in a **Kiro-managed sandbox** in us-east-1 or eu-central-1; admins can connect them to a VPC, but the public docs we read do not offer bring-your-own sandbox. Kiro CLI also runs in a local container (Docker Sandboxes lists it). Anthropic's Agent SDK hosting guide runs the SDK as a long-lived process in a container, and Claude Managed Agents now support **self-hosted sandboxes** (beta: the agent loop stays at Anthropic, tool execution runs on infrastructure you control) and MCP tunnels (preview).

*Scenario:* 200 developers use Kiro and Claude Code. Today each agent runs on a laptop with the developer's own credentials and open internet. With sbx, a developer (or CI) starts a coding-agent task; sbx claims a sandbox from the warm pool with the repo cloned, no long-lived secrets, LLM calls through the AI gateway with the developer as `on_behalf_of`, egress limited to package registries and Git, and the run recorded. Claude Managed Agents point their self-hosted sandbox at sbx, so tool execution happens on our network. Kiro web/cloud sessions stay in Kiro's sandbox (VPC-connected) until it supports a self-hosted backend; Kiro CLI runs in sbx today.

*Why this beats the alternatives:* laptops have no isolation and no central audit; vendor sandboxes (Kiro cloud, E2B, Daytona, Modal) keep code and secrets outside our network; AgentCore Runtime is built for deployed agents, not an IDE-driven coding loop per developer. *Where it loses:* developer experience. If starting a sandboxed run is slower than running locally, developers will skip it; the warm pool and a one-command start are required.

### 3. Amazon Quick agents and bot platforms

*Facts:* Amazon Quick agents, flows and automations run inside the Quick service. Quick connects to **remote MCP servers only**, including private ones over a VPC connection; admins must turn on each discovered tool; automated workflows use service-level credentials, not the user's; and AWS states that the service "does not evaluate the trustworthiness of a third-party MCP server". Logging is CloudTrail plus vended chat logs, with no built-in real-time alerting.

*Scenario:* finance builds a Quick flow that reads invoices and updates the ERP; HR has a Copilot Studio bot. sbx cannot host either. Instead, the ERP and HR tools they call are MCP servers **hosted in sbx behind the AI gateway**, reached by Quick over a VPC connection. Each call is authenticated, rate-limited, logged with the calling agent, and risky writes go to approval. Web tasks they need use the Webvoy broker as an MCP tool. Their own runtime stays governed by Quick's controls (deny-by-default capabilities, human-in-the-loop task center).

*Why sbx here:* it closes the gap AWS itself names: someone has to vet and run the MCP servers and watch the actions. *Where it loses:* it cannot see inside the Quick or bot runtime (prompts, reasoning); that stays with the vendor's logs.

### Why Agent Sandbox + Substrate and not the others

| Option | Good at | Why not the sbx core |
|---|---|---|
| AgentCore Runtime / Browser | managed, per-session isolation, recording | AWS-only; agent must be deployed there; no hosting of third-party coding agents or self-hosted models on our kernel |
| Google Agent Platform sandbox / GKE Agent Sandbox | gVisor, strong defaults | Agent Platform is GCP-only; GKE Agent Sandbox *is* the same upstream project we use, so we keep that part |
| E2B, Daytona, Modal, Browserbase | fast start, great DX | SaaS: code, data and secrets leave our network; fine for low-risk dev, not for regulated data |
| Plain Kubernetes Deployments | familiar | no per-session lifecycle, warm pools, suspend/resume or sandbox runtime by default |
| **k8s Agent Sandbox + Substrate (+ OpenShell policy)** | open, any cloud or on-prem, per-session pods, warm pools, gVisor, suspend/resume, our egress and identity | we run it; that is the cost |

## Decisions

| # | Decision |
|---|---|
| S1 | sbx is positioned as the **promotion control plane + hostile/untrusted-agent runtime**, not as a generic dev environment. |
| S2 | Agents built on AgentCore or Agent Platform keep their own dev → staging → prod. sbx adds a **gate**: the agent bundle must pass G0–G2 (schema, evals, red-team, policy diff) before the team promotes it on its own platform. |
| S3 | Third-party, open-source, self-hosted-model, and long-horizon agents run *on* sbx through staging, then promote to EKS prod or to a managed runtime. |
| S4 | All runtimes route LLM/MCP through the one AI gateway (PrivateLink / PSC for managed runtimes), so governance is the same everywhere. |
| S5 | **Re-check every 6 months**: if AgentCore / Agent Platform / Agent 365 can enforce our gates and export evidence across clouds, shrink sbx to the hostile-agent runtime only. |
| S6 | Development agents (Kiro CLI, Claude Code, Agent SDK, Claude Managed Agents self-hosted sandboxes) are the **first production use case** for sbx; SaaS agents (Quick, bot platforms) are governed through sbx-hosted MCP tools and the browser broker, not hosted. |

## Who would use sbx and why (one line each)

- **Security / risk**: one place to see every agent's identity, permissions, red-team results and recordings, regardless of cloud.
- **A team on AgentCore**: runs the same eval/red-team gate in CI; no change to their runtime.
- **A team adopting an open-source or vendor agent**: the only approved place to run it before it is vetted.
- **Platform team**: one policy language, one gateway, one dashboard.

Use-case sources: [Kiro cloud sessions](https://kiro.dev/docs/cloud-sessions/), [Kiro autonomous agent](https://kiro.dev/blog/introducing-kiro-autonomous-agent/), [Docker Sandboxes: Kiro](https://docs.docker.com/ai/sandboxes/agents/kiro/), [Agent SDK hosting](https://code.claude.com/docs/en/agent-sdk/hosting), [Claude Managed Agents self-hosted sandboxes](https://claude.com/blog/claude-managed-agents-updates), [AWS Quick AI and agent security](https://docs.aws.amazon.com/quick/latest/userguide/sec-agentic-security.html), [Kubernetes Agent Sandbox](https://kubernetes.io/blog/2026/03/20/running-agents-on-kubernetes-with-agent-sandbox).
