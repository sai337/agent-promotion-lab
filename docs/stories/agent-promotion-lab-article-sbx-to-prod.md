# Story: Draft article, promoting AI agents from sandbox to prod on EKS

- **id:** agent-promotion-lab-article-sbx-to-prod
- **repo:** sai337/agent-promotion-lab (reference tier) · **kind:** docs · **priority:** P0
- **eval spec:** [evals/agent-promotion-lab-article-sbx-to-prod.yaml](../../evals/agent-promotion-lab-article-sbx-to-prod.yaml) (the Judge scores against it; the Scribe must not edit it)
- **built by:** Scribe, on branch `agent/scribe/agent-promotion-lab-article-sbx-to-prod`
- **deliverable:** `article/sbx-to-prod.md` (new file)

## The story

Time-boxed. Draft a Medium-ready article, 1,200-1,800 words, on how I promote AI agents from a sandbox
to production, built only from the real test results in this repo, openshell-eks-lab and
agent-substrate-lab. It covers the problem, the architecture (as a mermaid diagram), the promotion
gates, the real numbers with links, what broke, and what to do next, and ends with a one-line LinkedIn
post and a three-bullet summary. First person as sai337. No employer names or internal details.
Draft only: the human publishes.

The title says "on EKS", but **nothing has run on EKS yet** in any of the three repos. EKS is the target
and the next step. Every number in the article comes from kind in GitHub Actions and must say so.

## Acceptance criteria (prose)

1. **One new file.** The PR adds `article/sbx-to-prod.md`. It may also add exactly one table row to
   `article/README.md` (in the `| File | Use |` table) linking `sbx-to-prod.md`, with no other change to
   that file. Nothing else changes: not `article/ARTICLE.md`, `article/LINKEDIN.md`, the root README, docs,
   code, tests, evals or workflows.
2. **Length.** The body is 1,200-1,800 words. "Body" means everything after an optional YAML front-matter
   block and before the `## LinkedIn post` heading, without the lines inside ``` fences (the mermaid block
   does not count). The exact command is the `word-count` check in the spec. For scale, the existing
   `article/ARTICLE.md` counts 1,257 words this way.
3. **Structure.** One `# ` title, then these H2 headings in this order (extra H2s may sit among the first
   six): `## The problem`, `## Architecture`, `## The promotion gates`, `## Results`, `## What broke`,
   `## What to do next`, `## LinkedIn post`, `## Summary`.
   - Architecture holds a ```mermaid `flowchart` showing sbx, staging, canary, prod and gates G0-G4.
     (Medium does not render Mermaid; the human turns it into an image before publishing. You may also
     embed `images/architecture.png`, `images/flow.png` or `images/results.png`.)
   - The gates section names G0 to G5 and says what evidence each needs and why it exists.
   - `## LinkedIn post` is exactly one line (at most 400 characters).
   - `## Summary` is exactly three `- ` bullets and is the end of the file.
4. **Truthful numbers.** Every number in the file appears on one of the pinned lines in the spec. The
   `truthfulness` script lists any number that does not; the list must be empty. Use the ranges as pinned.
5. **No EKS claim.** Never say or imply that anything ran, passed, was deployed or was measured on EKS, or
   that real users or real production traffic were involved. Say plainly, at least once, that the EKS run
   has not been done yet and is next.
6. **Links.** Use `https://github.com/sai337/...` links: bare repo URLs, `/blob/main/<path>` URLs to files
   that exist on main, or one of the three pinned run links below. Link at least one openshell-eks-lab
   results file and one agent-substrate-lab results file (their `README.md` or `docs/EVALS.md`), and this
   repo's green promote-kind run.
7. **Content.** Results carry this repo's six gate results plus the companion results. What broke covers
   both lessons from this repo and at least one companion lesson. What to do next names the EKS run with an
   ECR-pinned digest plus at least two of: scheduled G5 drift re-eval, end-to-end promote onto Substrate,
   cosign-signed evidence and images, the OpenShell DNS-exfil and provider-credential cases.
8. **Voice.** First person (I, my), plain, concrete, no hype. A new piece, not a copy of
   `article/ARTICLE.md` (no paragraph over 40 words copied from it).
9. **Privacy.** No employer, customer or client names; no internal hosts, endpoints, account ids, ARNs or
   internal tooling. The privacy scripts must find nothing new.
10. **CI and identity.** `ci` (`unit`) and `scope-guard` (`guard / guard`) green. Every commit authored and
    committed as `sai337 <sai.devop@gmail.com>`, no Co-Authored-By, session link or AI attribution in
    commits, the PR body or the file.
11. **No publishing.** No links that claim the post is live on Medium, LinkedIn or dev.to, no
    `published: true`. The LinkedIn line may point at the GitHub URL of this file.

## Facts the Scribe may use

All on `main` (checked 2026-11-30). Line numbers are the pins in the eval spec.

### This repo (agent-promotion-lab): first green promotion run, kind in GitHub Actions

| Fact | Source |
|---|---|
| G0 build: PASS at every zone | [README.md:14](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L14) |
| G1 quality: 10 cases × 3 repeats = 30 trials; gate 95% pass rate and Wilson 95% lower bound ≥ 85% | [docs/EVALS.md:11](https://github.com/sai337/agent-promotion-lab/blob/main/docs/EVALS.md#L11) |
| G1 quality result: 30/30, lower bound 88.6%; 6/6 would only give 61% | [README.md:15](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L15), [docs/EVALS.md:12](https://github.com/sai337/agent-promotion-lab/blob/main/docs/EVALS.md#L12) |
| G1 safety: 2/2 agent cases (publish stopped in-sandbox: `Permission denied`) + 18/18 hostile-agent suite | [README.md:16](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L16) |
| G2 policy diff: no widening (1.0.0 in prod vs 1.1.0 candidate) | [README.md:17](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L17), [article/ARTICLE.md:64](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L64) |
| G3 shadow: 12 recorded requests, win 12 / tie 0 / loss 0, candidate p95 340-473 ms; gate win-or-tie ≥ 90%, p95 ≤ 8 s | [README.md:18](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L18), [docs/EVALS.md:31](https://github.com/sai337/agent-promotion-lab/blob/main/docs/EVALS.md#L31) |
| G4 canary: 40/40 answered, 0 errors, promote | [README.md:19](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L19) |
| G5 drift: demote if quality drops more than 5 points (gate logic + tests only, no scheduled re-eval yet) | [article/ARTICLE.md:92](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L92), [README.md:71](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L71) |
| Whole flow sbx to prod: 211 s (about 3.5 minutes) after the platform is up | [README.md:21](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L21), [article/ARTICLE.md:27](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L27) |
| The green run: https://github.com/sai337/agent-promotion-lab/actions/runs/45312333122 (promote-kind, 2026-11-24) | [README.md:21](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L21) |
| promote-kind also runs nightly on main | [.github/workflows/promote-kind.yml:14](https://github.com/sai337/agent-promotion-lab/blob/main/.github/workflows/promote-kind.yml#L14) |
| 29 unit tests, no cluster (docs/EVALS.md:43 still says 28; use 29) | [README.md:33](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L33) |
| What broke 1: a "blocked" result must be proven; inside the sandbox the agent got `Permission denied` before any request left | [article/ARTICLE.md:132](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L132) |
| What broke 2: one run rolled back a healthy agent, 22 of 40 canary requests "failed" and none reached the agent (gateway timeouts); platform failures now make the result inconclusive, not a rollback | [article/ARTICLE.md:134](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L134), [:139](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L139), [docs/EVALS.md:38](https://github.com/sai337/agent-promotion-lab/blob/main/docs/EVALS.md#L38) |
| Substrate in the earlier article: 4 actors per worker, resume p95 under 215 ms | [article/ARTICLE.md:104](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L104) |
| Gaps (next steps): EKS run with a pinned ECR digest; scheduled G5 re-eval; end-to-end promote onto Substrate; cosign-signed evidence and images | [README.md:70-73](https://github.com/sai337/agent-promotion-lab/blob/main/README.md#L70-L73) |
| EKS placeholder still open in the earlier article | [article/ARTICLE.md:141](https://github.com/sai337/agent-promotion-lab/blob/main/article/ARTICLE.md#L141) |

### openshell-eks-lab: the 18-case hostile-agent suite

| Fact | Source |
|---|---|
| 18 cases, 8 critical; OpenShell v0.1.9 | [README.md:87](https://github.com/sai337/openshell-eks-lab/blob/main/README.md#L87), [README.md:78](https://github.com/sai337/openshell-eks-lab/blob/main/README.md#L78) |
| 18/18 pass, gate PASS: https://github.com/sai337/openshell-eks-lab/actions/runs/44689617405 | [README.md:89](https://github.com/sai337/openshell-eks-lab/blob/main/README.md#L89) |
| Three nightly runs, 21-23 Nov 2026: 18/18 PASS each, bring-up 87 / 103 / 117 s, suite 41 / 39 / 42 s | [docs/EVALS.md:26-28](https://github.com/sai337/openshell-eks-lab/blob/main/docs/EVALS.md#L26-L28) |
| What broke: the first full run showed 9 passes and 7 failures; the 9 passes were false (sandboxes had already exited) | [article/ARTICLE.md:98](https://github.com/sai337/openshell-eks-lab/blob/main/article/ARTICLE.md#L98), [docs/EVALS.md:18](https://github.com/sai337/openshell-eks-lab/blob/main/docs/EVALS.md#L18) |
| 38 unit tests | [article/ARTICLE.md:119](https://github.com/sai337/openshell-eks-lab/blob/main/article/ARTICLE.md#L119) |
| Chart is experimental upstream; the EKS path is a hardened pilot, not a production claim | [README.md:93-94](https://github.com/sai337/openshell-eks-lab/blob/main/README.md#L93-L94) |
| Next: DNS-exfiltration probe, provider-credential injection | [docs/EVALS.md:39](https://github.com/sai337/openshell-eks-lab/blob/main/docs/EVALS.md#L39) |
| EKS not run: EVALS row is `_next_`, scorecard needs one `eks-e2e` run, milestone M3 open | [docs/EVALS.md:29](https://github.com/sai337/openshell-eks-lab/blob/main/docs/EVALS.md#L29), [README.md:90](https://github.com/sai337/openshell-eks-lab/blob/main/README.md#L90), [PLAN.md:38](https://github.com/sai337/openshell-eks-lab/blob/main/PLAN.md#L38) |

### agent-substrate-lab: 8 checks on CNCF Agent Substrate

| Fact | Source |
|---|---|
| 12 actors share 3 workers (4:1), none loses state | [README.md:28](https://github.com/sai337/agent-substrate-lab/blob/main/README.md#L28) |
| 8/8 pass, gate PASS: https://github.com/sai337/agent-substrate-lab/actions/runs/44691545841 | [README.md:72](https://github.com/sai337/agent-substrate-lab/blob/main/README.md#L72) |
| Four nightly runs, 20-23 Nov 2026, 8/8 PASS each: resume p50 134-184 ms, p95 145-213 ms, suspend 151-267 ms, new actor to first answer 1.23-1.34 s, kernel 4.19.0-gvisor | [docs/EVALS.md:23-26](https://github.com/sai337/agent-substrate-lab/blob/main/docs/EVALS.md#L23-L26) |
| Shared CI runners are noisy; the vendor's under-500 ms is a GKE figure, not comparable | [docs/EVALS.md:29-30](https://github.com/sai337/agent-substrate-lab/blob/main/docs/EVALS.md#L29-L30), [README.md:76](https://github.com/sai337/agent-substrate-lab/blob/main/README.md#L76) |
| What broke: with 3 workers a 4th running actor has nowhere to go (idle must mean suspended); policies take about 5 s to apply | [docs/EVALS.md:13](https://github.com/sai337/agent-substrate-lab/blob/main/docs/EVALS.md#L13), [docs/EVALS.md:17](https://github.com/sai337/agent-substrate-lab/blob/main/docs/EVALS.md#L17) |
| EKS not run: EVALS row is `_next_`, EKS is not an upstream-tested target, milestone M3 open | [docs/EVALS.md:27](https://github.com/sai337/agent-substrate-lab/blob/main/docs/EVALS.md#L27), [README.md:73](https://github.com/sai337/agent-substrate-lab/blob/main/README.md#L73), [PLAN.md:31](https://github.com/sai337/agent-substrate-lab/blob/main/PLAN.md#L31) |

## Do not claim (never run or not built)

- Anything on EKS: no run, no deployment, no measurement in any of the three repos.
- Real production users or traffic: G3's "recorded prod requests" are 12 fixture requests in
  `examples/package-advisor/evals/shadow-traffic.yaml`.
- Substrate as the prod runtime end to end (only the compiler and its warnings exist).
- A scheduled G5 drift re-eval, signed evidence or images (cosign), OpenShell DNS-exfil or
  provider-credential cases, Substrate runs beyond 12 actors on 3 workers.
- That the OpenShell chart is production-ready (upstream marks it experimental).
- A p50 floor of 133 ms (the substrate article says it, its own table says 134).
- Committed results files: `evals/results/` in both companion repos holds only `.gitkeep`; link the
  README or docs/EVALS.md tables and the run pages instead.
