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

## Decisions

| # | Decision |
|---|---|
| S1 | sbx is positioned as the **promotion control plane + hostile/untrusted-agent runtime**, not as a generic dev environment. |
| S2 | Agents built on AgentCore or Agent Platform keep their own dev → staging → prod. sbx adds a **gate**: the agent bundle must pass G0–G2 (schema, evals, red-team, policy diff) before the team promotes it on its own platform. |
| S3 | Third-party, open-source, self-hosted-model, and long-horizon agents run *on* sbx through staging, then promote to EKS prod or to a managed runtime. |
| S4 | All runtimes route LLM/MCP through the one AI gateway (PrivateLink / PSC for managed runtimes), so governance is the same everywhere. |
| S5 | **Re-check every 6 months**: if AgentCore / Agent Platform / Agent 365 can enforce our gates and export evidence across clouds, shrink sbx to the hostile-agent runtime only. |

## Who would use sbx and why (one line each)

- **Security / risk**: one place to see every agent's identity, permissions, red-team results and recordings, regardless of cloud.
- **A team on AgentCore**: runs the same eval/red-team gate in CI; no change to their runtime.
- **A team adopting an open-source or vendor agent**: the only approved place to run it before it is vetted.
- **Platform team**: one policy language, one gateway, one dashboard.
