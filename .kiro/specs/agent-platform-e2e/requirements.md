# Requirements: agent sandbox platform, sbx to prod

1. WHEN an agent bundle enters a zone THE SYSTEM SHALL require every gate listed for that zone in config/platform.yaml and record evidence.
2. THE SYSTEM SHALL run each agent on the runtime its bundle names (OpenShell or Agent Substrate) with a policy compiled from one source.
3. WHILE running in any zone an agent SHALL reach only the AI gateway and the Webvoy service; all other egress SHALL be denied and logged.
4. An agent SHALL never hold a provider credential; the gateway SHALL authenticate the agent by a short-lived, audience-bound workload token and inject credentials.
5. WHEN an agent's identity is revoked THE SYSTEM SHALL cut it off within 30 seconds.
6. Every LLM, MCP and browser call SHALL be traced with agent, zone and version, and be visible on the zone dashboard.
7. Long-horizon agents SHALL pass checkpoint/resume, step-cap, budget-cap and 24 h soak gates before prod.
8. Images SHALL be scanned, carry an SBOM, be signed, and be referenced by digest in staging, canary and prod.
9. The EKS clusters SHALL meet the baseline in docs/PLATFORM-PLAN.md section 4 before any agent runs there.
10. All of the above SHALL be provable by scripts whose results are committed as reports.
