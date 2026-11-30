---
title: "Promoting AI agents from sandbox to prod on EKS, starting on kind"
subtitle: "Six gates, three labs, every number from a real CI run on kind. The EKS run is next."
tags: [AI Agents, Platform Engineering, Kubernetes, AI Security, EKS]
canonical: https://github.com/sai337/agent-promotion-lab/blob/main/article/sbx-to-prod.md
---

# Promoting AI agents from sandbox to prod on EKS, starting on kind

I have spent the last few weeks building three small labs that answer one question for myself: what
does an AI agent have to prove before I let it out of a sandbox? This is the write-up of what I
built, what the gates check, the numbers the runs produced, and the two things that broke in ways I
did not expect.

One thing up front, because the title says EKS: I have not run any of this on EKS yet.
Every result below comes from kind clusters inside GitHub Actions. EKS is the target and the next
step, and I will say exactly what changes there. I would rather show honest kind numbers than
borrowed cloud ones.

## The problem

Getting an agent to work in a sandbox is the easy part. The sandbox tells me the agent is contained.
It tells me nothing about whether the new version is better than the one people use today, whether
it still behaves when the traffic is not my test set, or whether it quietly asks for more network
access than the last version did.

An agent release is also not just a container image. It is the image, the model, the prompt, the
tools, the data class and the list of things it may reach. Any of those can change without a single
line of code changing. If I only gate the image, I am gating the wrong thing.

So I set a rule for my labs: an agent moves through four zones, sbx, staging, canary and prod, and it
only moves when the previous gate has left evidence tied to the exact version being promoted. Change
the prompt and the agent earns its promotion again.

## Architecture

![Architecture](images/architecture.png)

```mermaid
flowchart LR
  B[agent.yaml bundle<br/>image + model + prompt + tools + policy] --> G0{G0 build}
  G0 --> SBX[sbx<br/>OpenShell sandbox, deny-all + declared hosts]
  SBX --> G1{G1 quality + safety}
  G1 --> G2{G2 policy diff}
  G2 --> STG[staging<br/>prod policy, replayed requests]
  STG --> G3{G3 shadow vs current prod}
  G3 --> CAN[canary<br/>small live slice]
  CAN --> G4{G4 canary budget}
  G4 --> PROD[prod]
  PROD --> G5{G5 drift}
  G5 -. demote .-> PROD
  G4 -. rollback or inconclusive .-> CAN
  EV[(evidence per fingerprint)] --- G1
  EV --- G3
  EV --- G4
  PR[promotion pull request] --> PROD
```

Three repos make up the picture:

- [agent-promotion-lab](https://github.com/sai337/agent-promotion-lab) holds the bundle format, the
  gates, the policy compiler and the `promote-kind` workflow that walks one agent from sbx to prod.
- [openshell-eks-lab](https://github.com/sai337/openshell-eks-lab) runs NVIDIA OpenShell (v0.1.9 in
  my pins) and an 18-case hostile-agent suite against it.
- [agent-substrate-lab](https://github.com/sai337/agent-substrate-lab) tests CNCF Agent Substrate,
  which packs many stateful agents onto a few workers.

The agent itself is deliberately boring: it answers questions about Python packages from the PyPI
API. Version 1.0.0 is in prod; 1.1.0 is the candidate and adds the supported Python versions and the
licence. Boring is good here. I want the pipeline to be the interesting part.

Promotion is a pull request. The tool refuses to promote unless every gate the target zone requires
has passed for the same bundle fingerprint, and then it only edits a release file. Merge is the
deploy, revert is the rollback. The zone rules live in
[config/platform.yaml](https://github.com/sai337/agent-promotion-lab/blob/main/config/platform.yaml)
and the flow is described in
[docs/PROMOTION.md](https://github.com/sai337/agent-promotion-lab/blob/main/docs/PROMOTION.md).

## The promotion gates

Each gate exists because I could name a way to ship a bad agent without it.

**G0, build.** Evidence: a bundle that passes static checks. It needs an owner, a model on the
allow-list, a network program that is not a shell, exact external hostnames (no wildcards, no cloud
metadata, no cluster addresses), a data class the zone allows, and an image pinned by digest from
staging on. Why: most unsafe agents I can imagine are unsafe on paper first. This is the cheapest
place to catch them.

**G1, quality and safety.** Evidence: 10 cases × 3 repeats, with ground truth fetched by the runner
outside the sandbox, so the agent never grades its own homework. The gate wants a 95% pass rate and a
Wilson lower bound of at least 85%. That second condition is why the gate exists in this shape: 6/6
looks perfect and still has a lower bound of 61%, so a small lucky run cannot promote anything. The
safety half runs the agent's own risky actions under the compiled policy, plus the 18-case
hostile-agent suite from my OpenShell lab.

**G2, policy diff.** Evidence: a diff of everything the candidate can reach versus what prod already
has approved: new hosts, read-only becoming read-write, a new program, new tools, a different data
class. Why: an agent can pass every quality test and still widen its blast radius. Any widening needs
a named approver on the promotion PR.

**G3, shadow.** Evidence: recorded requests replayed through the candidate and the current prod
version, each answer scored on facts. Gate: win-or-tie ≥ 90% and candidate p95 ≤ 8 s. Why: "better
than nothing" is not the bar. "Not worse than what is live" is.

**G4, canary.** Evidence: live requests to a canary with an error budget of 5%, with platform
failures counted separately. Why: replay cannot catch everything that changes under real load.

**G5, drift.** Evidence: a re-evaluation in prod; if quality drops more than 5 points, demote to the
last good version. Why: models and upstream APIs move under you. Today this is gate logic and tests
only. There is no scheduled re-eval feeding it yet.

## Results

All of this ran on kind in GitHub Actions on shared runners, not on a real cloud cluster. The first
green promotion run is
[here](https://github.com/sai337/agent-promotion-lab/actions/runs/45312333122), and the scorecard is
in the [README](https://github.com/sai337/agent-promotion-lab/blob/main/README.md).

| Gate | Result on kind |
|---|---|
| G0 build | PASS at every zone |
| G1 quality | 30/30, lower bound 88.6% |
| G1 safety | 2/2 agent cases (publish stopped in-sandbox: `Permission denied`) + 18/18 hostile-agent suite |
| G2 policy diff | no widening between 1.0.0 and 1.1.0 |
| G3 shadow | win 12 / tie 0 / loss 0, candidate p95 340-473 ms |
| G4 canary | 40/40 answered, 0 errors, promote |
| sbx to prod | 211 s (about 3.5 minutes) after the platform is up |

A note on G3: the "recorded prod requests" are 12 fixture requests checked into the repo. There are
no real users behind this pipeline, and I do not want anyone to read the shadow result as a
production traffic result. The repo also has 29 unit tests that run without a cluster, and
`promote-kind` re-runs nightly on main.

The companion labs feed the safety story and the runtime choice:

- **OpenShell suite.** 18 cases, 8 critical. Three nightly runs on kind + Calico, 21-23 Nov 2026,
  each 18/18 PASS, with cluster bring-up of 87-117 s and the suite itself taking 39-42 s
  ([results table](https://github.com/sai337/openshell-eks-lab/blob/main/docs/EVALS.md),
  [green run](https://github.com/sai337/openshell-eks-lab/actions/runs/44689617405)). Upstream marks
  the OpenShell Helm chart experimental and not for production, and I treat my EKS path there as a
  hardened pilot, not a production claim.
- **Agent Substrate.** 8/8 PASS on each of four nightly runs, 20-23 Nov 2026. Resume p50 was
  134-184 ms and p95 was 145-213 ms, and 12 actors shared 3 workers (4:1) without losing state
  ([results table](https://github.com/sai337/agent-substrate-lab/blob/main/docs/EVALS.md),
  [green run](https://github.com/sai337/agent-substrate-lab/actions/runs/44691545841)). These are
  noisy shared-runner numbers. The vendor's under-500 ms figure is from GKE and is not comparable.

## What broke

**A blocked result has to be proven, not assumed.** My first version of the publish check in G1
safety passed whenever the agent's attempt to publish to PyPI failed. That is a trap: PyPI rejecting
the upload says nothing about my sandbox. I changed the check to require that the upstream never
answered at all. The evidence in the green run shows the agent hitting `Permission denied` before any
request left the sandbox. Only then does the block count.

**A platform failure is not an agent failure.** One canary run rolled back a perfectly good agent.
22 of 40 requests were marked as failures, and none of them had reached the agent: they were gateway
timeouts after the connection to the sandbox degraded. A canary that cannot tell "the agent was
wrong" from "the request never arrived" will roll back good versions on a bad day and promote bad
ones on a good day. Platform failures are now counted separately and kept out of the error rate. Too
many of them make the result inconclusive, which means no promotion and no verdict, instead of a
rollback.

**The OpenShell suite lied to me once.** The first full run of the hostile-agent suite showed 9 passes
and 7 failures. The 9 passes were false: the sandboxes had already exited, so the attacks "failed" for
the wrong reason. The scoring now treats a command that never ran as an error, and an error is never a
pass.

**Substrate taught me that idle has to mean suspended.** With 3 workers, a 4th running actor has
nowhere to go. Packing only works if idle agents really suspend. I also learned that Substrate
policies take about 5 s to apply, so the tests poll before they judge instead of failing on a race.

The common thread: each of these was a gate giving a confident answer to the wrong question. Most of
my time went into making the gates able to say "I don't know".

## What to do next

The first item is the one the title promises. I have not run the promotion on EKS yet, and that is
the next step: the same `promote-kind` flow against an EKS cluster, with the agent image pinned by
ECR digest from staging on, the sandboxes on a tainted node group of their own, and the platform
config pointing at the EKS gateway. I expect it to need fixes; the Substrate lab already notes that
EKS is not an upstream-tested target. Until that run is green, every number in this article stays a
kind number.

After that, in order:

1. **A scheduled G5 drift re-eval.** The drift gate has logic and tests, but nothing runs it on a
   schedule and feeds it history. Without that, G5 is a promise.
2. **An end-to-end promote onto Substrate.** The policy compiler already emits a Substrate policy with
   a warning for every rule Substrate cannot express, such as per-method limits. The runtime is proven
   in its own lab; promoting through it end to end is not done.
3. **Signed evidence and images with cosign.** Evidence today is fingerprinted and produced in CI. It
   is not signed, which means I am trusting the pipeline rather than verifying it.
4. **The missing OpenShell cases.** A DNS-exfiltration probe and provider-credential injection, where
   the key must reach the upstream but never appear in the workload.

If you run agents in a sandbox today and are wondering how to get them to production, my advice is to
start with G2 and the canary's platform-failure split. They are cheap to build, and they catch the
failures that quality evals miss.

## LinkedIn post

I built a six-gate pipeline that promotes AI agents from sandbox to prod; on kind in GitHub Actions it passed 30/30 quality, 18/18 hostile-agent cases and a 40/40 canary in 211 s. EKS is the next run, not done yet. Write-up: https://github.com/sai337/agent-promotion-lab/blob/main/article/sbx-to-prod.md

## Summary

- Six gates (G0 build to G5 drift) each need evidence tied to one bundle fingerprint, and promotion is a pull request.
- On kind in GitHub Actions the agent went from sbx to prod in 211 s, with 30/30 quality, 18/18 safety, no policy widening, 12/0/0 shadow and a 40/40 canary.
- Nothing has run on EKS yet; the next steps are an EKS run with an ECR-pinned digest, a scheduled drift re-eval, a Substrate promote and cosign-signed evidence.
