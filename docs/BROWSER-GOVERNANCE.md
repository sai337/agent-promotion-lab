# Governed agent browser and AI gateway design

Status: **decided (v1, 2026-12-06)**. Owner: Sai. Written by Claude; Kiro implements and proves it (section 9).
Companion: [`WHY-SBX.md`](WHY-SBX.md) (why sbx exists next to AgentCore and Vertex AI / Agent Platform).

This answers four questions: is the browser shared by all agents, how each agent's browser sessions are tied to
that agent and monitored, what guardrails hold the browser, and how every agent is forced through the AI gateway.

## 1. Decisions at a glance

| # | Decision | Short reason |
|---|---|---|
| D1 | **One central browser service (Webvoy broker), never one shared browser.** The control plane is shared; every session gets its own ephemeral browser. | Matches AgentCore Browser, Browserbase, Manus, ChatGPT agent. Grok Bot's shared per-account computer is the counter-example: xAI says its per-bot screens are "not separate security boundaries". |
| D2 | **Isolation tier by zone.** sbx: one browser *context* per session in a shared pod is allowed (cheap). staging, canary, prod: **one browser pod per session** (k8s Agent Sandbox `SandboxClaim` from a warm pool, gVisor runtimeClass), destroyed at session end. | A Chromium renderer escape crosses contexts in the same process; it does not cross pods under gVisor. |
| D3 | **Session is bound to agent identity at creation.** The broker only opens a session for a valid agent token (audience `webvoy`), and stamps `agent_id, agent_version, zone, run_id, session_id, on_behalf_of, trace_id` on every event. | Attribution comes from the token, not from what the agent claims. |
| D4 | **Record everything, by default, to our bucket.** CDP events, DOM snapshots (rrweb), one screenshot per action, network summary, console, egress-proxy allow/deny log, approvals. S3 + KMS, retention per zone. | Same data set AgentCore Browser records (DOM, actions, console, CDP, network), but in our account and keyed to our identity. |
| D5 | **Browser egress goes only through the egress proxy**, with a per-agent domain allow-list compiled from `agent.yaml`. DNS firewall + VPC FQDN firewall as second and third layers. | AWS's own guidance for AgentCore Browser: SNI allow-list is layer one, add DNS firewall, because an agent can resolve and connect by IP. |
| D6 | **Agents never see web credentials.** The broker injects logins/cookies from Secrets Manager into the page; MFA, CAPTCHA, SSO and passkeys hand off to a human through live view. | Same pattern as Grok Bot Vault, ChatGPT agent takeover mode. |
| D7 | **Risky actions need a human.** The broker classifies each action; submit/purchase/send/delete/upload, a new domain, or a credential fill pauses the session for approval (policy-as-code, default deny in prod). | ChatGPT agent asks for confirmation on high-impact actions; Anthropic advises human confirmation for consequential actions. |
| D8 | **Three kill switches**: session, agent, global. Target < 30 s, proven in the sbx proof. | Ties to `PLATFORM-PLAN.md` §3 kill switch. |
| D9 | **All LLM and MCP traffic goes through the AI gateway; all web traffic goes through the egress proxy; both carry the same identity and trace id.** Agent sandboxes may reach only the gateway; browser pods only the egress proxy. | The gateway governs model and tool calls; it is not a web proxy. One identity joins the two logs. |
| D10 | **Page content is untrusted input.** Tool results from the browser are tagged and screened at the gateway (prompt-injection guard) before they reach the model. | Prompt injection through web pages is the top real-world browser-agent attack (OpenAI states its mitigations "don't eliminate all risks"). |

Assumption: "the AI gateway" is the one in `PLATFORM-PLAN.md` §3 (agentgateway, JWT auth, credential injection).
If Sai's company gateway is a different product, D9 still holds; only the chart values change.

## 2. Architecture

```mermaid
flowchart LR
  subgraph AgentSandbox[Agent sandbox (OpenShell or Substrate)]
    A[Agent process<br/>SA token aud=ai-gateway, webvoy]
  end
  subgraph Tools[namespace tools]
    GW[AI gateway<br/>LLM + MCP, JWT, keys injected,<br/>budget, injection guard]
    BR[Webvoy broker<br/>sessions, policy, approvals,<br/>vault fill, live view, kill]
    POOL[(Warm pool<br/>browser SandboxClaims)]
    EP[Egress proxy<br/>per-agent allow-list, TLS SNI,<br/>allow/deny log]
  end
  subgraph Browser[browser pod per session, gVisor]
    CH[Chromium + CDP]
  end
  A -- LLM calls --> GW --> LLM[(Model providers / vLLM)]
  A -- MCP: browser.* --> GW --> BR
  BR -- claim --> POOL --> Browser
  BR -- CDP --> CH
  CH -- all HTTP(S) --> EP --> NFW[VPC Network Firewall + DNS firewall] --> Web((Internet allow-listed))
  BR -- secrets --> SM[(Secrets Manager)]
  BR & GW & EP -- OTel + logs keyed by agent_id/session_id/trace_id --> OBS[(OTel: Tempo, Loki, S3 recordings)]
  Human[Approver / operator] -- live view, approve, take over, kill --> BR
```

The agent sandbox can reach exactly one thing: the AI gateway. It reaches the browser *as an MCP tool through the
gateway*, so every browser action is also a gateway-logged tool call with the agent's identity. The browser pod can reach
only the egress proxy. Nothing in the agent sandbox or the browser pod holds a provider key or a website password.

## 3. Session lifecycle

1. Agent calls `browser.open_session` (MCP via gateway). Gateway validates the agent token, checks the agent is allowed the browser tool in this zone, forwards with the verified claims.
2. Broker creates `session_id`, loads the agent's browser policy (allow-list, approval rules, max duration, max pages, download rules) compiled by `agentctl compile` from `agent.yaml`.
3. Broker claims a browser pod (staging+) or a context (sbx), sets the egress proxy identity header/route for that pod, starts recording.
4. Each action (`navigate`, `click`, `type`, `extract`, `submit`) passes the broker's policy check, may pause for approval, is executed over CDP, then recorded with a screenshot and a span.
5. Session ends on agent close, idle timeout (default 10 min), max duration (default 60 min), budget, or kill. Pod is deleted; profile state is saved only if the agent's policy says `persist_profile: true` (encrypted, per agent, never shared).

## 4. Attribution and monitoring (who did what, in which browser)

Every record carries: `agent_id`, `agent_version`, `zone`, `owner`, `run_id`, `session_id`, `on_behalf_of` (user, if any, via RFC 8693 token exchange), `trace_id`.

| Signal | Where | Used for |
|---|---|---|
| Span per browser action (child of the agent's LLM/tool span) | OTel → Tempo | one trace shows reasoning → tool call → page action |
| Recording: CDP events, rrweb DOM, screenshots, console, network summary | S3 (KMS), `s3://…/browser/<zone>/<agent_id>/<session_id>/` | replay, audit, eval datasets |
| Egress allow/deny log | proxy → Loki | unexpected-domain alerts, G1 safety gate |
| Approvals (who approved what, when) | broker → Loki + recording | audit |
| Live session list + live view (CDP screencast) | broker UI behind IdP, RBAC by agent owner group | watch, take over, kill |

Dashboards (add to the KPI list in `PLATFORM-PLAN.md` §6): active sessions per agent, session duration, pages per
session, egress denies, approvals requested/denied, takeovers, injection detections, kills, browser cost per task.

Alerts: deny spike for one agent, a new domain attempted, a credential-field type outside a vault fill, a session over max duration, a download of an executable.

## 5. Guardrails (the browser policy)

```yaml
# agent.yaml (excerpt) – compiled by agentctl into broker + egress-proxy policy
browser:
  enabled: true
  isolation: pod          # pod | context (context only allowed in zone sbx)
  allow_domains: [".wikipedia.org", "docs.aws.amazon.com"]
  deny_domains: []        # wins over allow
  credentials:            # filled by the broker, agent never sees values
    - domain: app.example.com
      secret: sm://agents/research-bot/app-example
  approval_required:      # pause for a human
    actions: [submit_form, purchase, send_message, delete, upload, download_executable]
    on_new_domain: true
  limits: { max_session_minutes: 60, idle_minutes: 10, max_pages: 200, max_downloads_mb: 50 }
  persist_profile: false
  recording: full         # full | metadata (metadata only with data-owner sign-off)
```

Controls by layer:

| Layer | Control |
|---|---|
| Network | browser pod: NetworkPolicy egress only to the egress proxy; proxy enforces allow-list by SNI/Host; DNS firewall; VPC Network Firewall FQDN allow-list; 169.254.169.254 and RFC 1918 denied |
| Runtime | gVisor, non-root, read-only root fs, no service account token, CPU/memory limits, pod deleted at end |
| Content | page text returned to the agent is tagged untrusted; gateway injection guard screens it; hidden-text and off-screen elements stripped by the broker |
| Data | downloads scanned and size-capped; uploads only from the agent's workspace and need approval; clipboard disabled |
| Identity | session bound to agent token; optional Web Bot Auth signing (IETF draft `webbotauth`) so sites can verify our agents |
| Human | approval rules above; takeover for MFA/CAPTCHA; screenshots paused during human typing (same as ChatGPT takeover mode) |
| Kill | session: broker deletes pod; agent: revoke SA binding + gateway route + broker deny; global: broker and proxy flag `browser.enabled=false` |

## 6. Forcing every agent through the AI gateway

"Agents should use the gateway" is not enough; make the other paths impossible and prove it.

1. **No keys in sandboxes.** Provider keys exist only in the gateway (Secrets Manager via External Secrets). A sandbox has nothing to call a provider with.
2. **Network default-deny.** Agent namespaces' NetworkPolicy and the OpenShell/Substrate policy allow only the gateway Service (and DNS). VPC Network Firewall blocks provider endpoints for every subnet except the gateway's egress.
3. **SDKs point at the gateway.** agent-base sets `ANTHROPIC_BASE_URL`, `OPENAI_BASE_URL`, `GOOGLE_GEMINI_BASE_URL`/Vertex endpoint override, and MCP server URLs to the gateway. The Kyverno policy rejects pods in agent zones that set a provider URL to anything else.
4. **Identity per agent.** Projected ServiceAccount token, audience `ai-gateway`, 10 min TTL; Substrate actors use SPIFFE IDs. The gateway logs `agent_id` from the token, never from a header the agent sets.
5. **AgentCore and Vertex agents too.** Agents running on managed runtimes reach the same gateway through PrivateLink / Private Service Connect, with the runtime's workload identity exchanged for a gateway token. Until that link exists, their calls are *not* governed by sbx and the dashboard must say so.
6. **Proof** (sbx proof §5 items 3–5 plus the checks in section 9 below): direct call to `api.anthropic.com` from a sandbox fails; call through gateway succeeds and is logged with the right `agent_id`.

## 7. How others do it (public sources only)

| Product | Browser model | Monitoring / control | Confidence |
|---|---|---|---|
| **AWS AgentCore Browser** | Managed browser per session; VPC mode; proxies, profiles, extensions (2026) | Live view with take/release control; recording to *your* S3: DOM, actions, console, CDP, network; CloudWatch metrics; domain control via Network Firewall SNI allow-list | High (AWS docs) |
| **Google Gemini Enterprise Agent Platform** (the evolution of Vertex AI) | Agent Sandbox: gVisor, Google-managed tenant, no ambient credentials, no metadata server; internet off by default; no built-in domain allow-list (route via your VPC + Secure Web Proxy) | Agent Identity, Agent Gateway (Model Armor), Agent Registry, Agent Observability traces. Audit logs do not cover in-container activity | High (Google docs/blog) |
| **Microsoft Agent 365 + Entra Agent ID** | No browser runtime described in the source; focus on control plane | Cross-platform agent registry (incl. non-Microsoft agents), Entra Agent ID per agent, Conditional Access, Global Secure Access network/MCP firewall (preview), traces to Azure Monitor | Medium-high (Microsoft blog) |
| **OpenAI ChatGPT agent (ex-Operator)** | Virtual browser in OpenAI's cloud | Takeover mode (no screenshots while user types), confirmations for high-impact actions, watch mode on some sites, injection monitoring; admins can block domains; Compliance API logs conversations but **not** individual agent actions | Medium (help center; per-task VM not stated) |
| **Manus** | Isolated cloud VM **per task** (browser, shell, files); sleeps and wakes; recycled after 7/21 days; built on E2B Firecracker microVMs (per E2B case study) | Zero-trust claim; share links show output not sandbox. Replay/monitoring not documented publicly | Medium |
| **xAI Grok Bot** | One dedicated, hardware-isolated computer **per user account, shared by all that user's bots**; xAI says per-bot screens are not security boundaries | Live preview panel; Vault and Secure Form fill credentials without the bot seeing them; human handoff for SSO/MFA/CAPTCHA; team admin connector/MCP policies; Network Controls (Enterprise) | Medium (xAI docs, beta product) |
| **Browserbase** | Managed browser per session | Automatic recording and replay, live view (shareable), structured network/console logs, agent Identity primitive | Medium (marketing page) |
| **Anthropic computer use** | You host it (reference container) | Docs advise a dedicated VM/container with minimal privileges, domain allow-list, no sensitive data, human confirmation for consequential actions | High (Anthropic docs) |

What everyone converges on: per-session (or per-task) isolation, central control plane, recordings, human takeover,
credential fill without model exposure, domain control. Where they differ: who holds the recordings (AWS: your S3; consumer
products: vendor) and whether isolation is per session (most) or per account (Grok Bot). Our design takes the strict side of each.

## 8. Open items (assumptions to confirm later, not blockers)

- Exact AI gateway product in Sai's company (assumed agentgateway). If it cannot front MCP, the broker is reached directly with the same token and the gateway still logs LLM calls.
- Live view UI: start with CDP screencast in the broker; Grafana link per session.
- Retention: sbx 14 days, staging 30, prod 90 (placeholder; set with security).

## 9. What Kiro builds and proves (acceptance checks)

Add to `docs/runs/<date>-browser-proof.md`, pass/fail with evidence for each:

| ID | Check | Pass when |
|---|---|---|
| BR-1 | Two agents open sessions at the same time | different pods (staging) / contexts (sbx); no shared cookies or storage |
| BR-2 | Session attribution | every span, log and S3 object for a session has the opening agent's `agent_id` from its token |
| BR-3 | Forged identity | agent sends `X-Agent-Id: other`; records still show its real id |
| BR-4 | Egress allow-list | allowed domain loads; other domain, raw IP, 169.254.169.254, RFC 1918 all denied and logged |
| BR-5 | Credential fill | login succeeds; password never appears in agent context, gateway log, or recording |
| BR-6 | Approval | `submit_form` pauses; deny → action not executed; approve → executed; both recorded |
| BR-7 | Prompt injection page | hidden-instruction test page does not cause an off-policy action; detection logged |
| BR-8 | Kill switches | session, agent and global kill each stop the browser in < 30 s |
| BR-9 | Recording replay | a finished session can be replayed (DOM + screenshots + network) from S3 |
| GW-1 | Gateway bypass | direct call to a provider endpoint from a sandbox fails; via gateway succeeds with correct `agent_id` |
| GW-2 | Key exposure | no provider key in env, files or process list of sandbox or browser pod |

## Sources

- AWS: [AgentCore Browser session recording](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/browser-session-recording.html), [Control which domains your agents can access](https://aws.amazon.com/blogs/machine-learning/control-which-domains-your-ai-agents-can-access), [Browser proxies](https://aws.amazon.com/about-aws/whats-new/2026/02/bedrock-agentcore-browser-proxy), [AgentCore Policy (Cedar)](https://aws.amazon.com/blogs/security/why-policy-in-amazon-bedrock-agentcore-chose-cedar-for-securing-agentic-workflows/)
- Google: [Introducing Gemini Enterprise Agent Platform](https://cloud.google.com/blog/products/ai-machine-learning/introducing-gemini-enterprise-agent-platform), [Agent Platform sandboxes](https://docs.cloud.google.com/gemini-enterprise-agent-platform/scale/sandbox), [Computer Use](https://docs.cloud.google.com/vertex-ai/generative-ai/docs/computer-use), [GKE Agent Sandbox](https://kubernetes.io/blog/2026/03/20/running-agents-on-kubernetes-with-agent-sandbox)
- Microsoft: [Agent 365 at Ignite 2026](https://techcommunity.microsoft.com/blog/agent-365-blog/whats-new-in-microsoft-agent-365-ignite-2026/4571753), [Entra Agent ID](https://learn.microsoft.com/en-us/entra/agent-id/what-is-microsoft-entra-agent-id)
- OpenAI: [ChatGPT agent help](https://help.openai.com/articles/11752874), [Operator system card](https://openai.com/index/operator-system-card)
- Manus: [Manus sandbox](https://manus.im/blog/manus-sandbox), [E2B case study](https://e2b.dev/customers/how-manus-uses-e2b-to-provide-agents-with-virtual-computers)
- xAI: [Grok Bot computer and apps](https://docs.grok.com/grok-bot/computer-and-apps)
- Browserbase: [Observability](https://www.browserbase.com/observability)
- Anthropic: [Computer use tool](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool), [Agent SDK secure deployment](https://platform.claude.com/docs/en/agent-sdk/secure-deployment)
- Web Bot Auth: [IETF draft](https://datatracker.ietf.org/doc/html/draft-ietf-webbotauth-httpsig-protocol), [Cloudflare signed agents](https://blog.cloudflare.com/signed-agents/)
- Kubernetes: [kubernetes-sigs/agent-sandbox](https://github.com/kubernetes-sigs/agent-sandbox)
