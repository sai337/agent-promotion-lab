#!/usr/bin/env bash
# Phase 0 on a laptop, end to end, with a report Claude can review.
# Runs each step in .kiro/specs/agent-platform-e2e/tasks.md (Phase 0), keeps every log, and
# writes docs/runs/<date>-phase0-laptop.md with pass/fail, key numbers and failing output.
#   bash scripts/phase0.sh                 # all steps
#   STEPS="0.1 0.3 0.4" bash scripts/phase0.sh
#   LABS=~/labs (default: the folder that holds this repo)
# Step bodies are single-quoted on purpose: they expand when the step runs.
# shellcheck disable=SC2016
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABS="${LABS:-$(dirname "$ROOT")}"
DATE="$(date -u +%Y-%m-%d)"
LOGS="$ROOT/.work/phase0-$DATE"; mkdir -p "$LOGS"
REPORT="$ROOT/docs/runs/$DATE-phase0-laptop.md"
STEPS="${STEPS:-0.1 0.2 0.3 0.4 0.4z 0.5 0.6 0.7}"
declare -A RESULT NOTE

run() { # id title command (runs in a subshell, log to $LOGS/<id>.log)
  local id="$1" title="$2" cmd="$3" t0 rc
  case " $STEPS " in *" $id "*) ;; *) RESULT[$id]="SKIP"; NOTE[$id]="not selected"; return 0 ;; esac
  printf '\n==> %s %s\n' "$id" "$title"
  t0=$(date +%s)
  (set -euo pipefail; eval "$cmd") >"$LOGS/$id.log" 2>&1; rc=$?
  RESULT[$id]=$([ $rc -eq 0 ] && echo PASS || echo FAIL)
  NOTE[$id]="$(( $(date +%s) - t0 ))s"
  echo "    ${RESULT[$id]} (${NOTE[$id]}) log: $LOGS/$id.log"
}

run 0.1 "tools and Docker resources" '
  docker info --format "docker {{.ServerVersion}} cpus={{.NCPU}} mem={{.MemTotal}}"
  kind version; kubectl version --client; helm version --short
  go version; python3 --version; envsubst --version | head -1
  cpus=$(docker info --format "{{.NCPU}}"); mem=$(docker info --format "{{.MemTotal}}")
  [ "$cpus" -ge 8 ] || { echo "Docker has $cpus CPUs, needs 8"; exit 1; }
  [ "$mem" -ge 15000000000 ] || { echo "Docker has $mem bytes RAM, needs 16 GB"; exit 1; }'

run 0.2 "repos side by side in $LABS" '
  for r in openshell-eks-lab agent-substrate-lab agent-promotion-lab inference-lab; do
    [ -d "$LABS/$r/.git" ] || git clone -q "https://github.com/sai337/$r" "$LABS/$r"
    echo "$r $(git -C "$LABS/$r" rev-parse --short HEAD)"
  done'

run 0.3 "agent-base image" '
  cd "$ROOT"; out=$(make base-image 2>&1); echo "$out"
  grep -q "user: 1500:1500" <<<"$out"; ! grep -q MISSING <<<"$out"'

run 0.4 "OpenShell platform + 18-case suite + promotion sbx to prod" '
  cd "$ROOT" && make sbx-promote
  PYTHONPATH=app python3 -m agentctl.cli --platform config/platform-kind.yaml status examples/package-advisor/agent.yaml'

run 0.4z "zone guardrails (sbx-zone chart) on the same kind cluster" '
  cd "$ROOT" && bash e2e/zone-smoke.sh'
# Free the laptop for Substrate.
case " $STEPS " in *" 0.4 "*|*" 0.4z "*) (cd "$ROOT" && make sbx-down) >>"$LOGS/0.4.log" 2>&1 ;; esac

run 0.5 "Agent Substrate: 8 SUB checks" '
  cd "$LABS/agent-substrate-lab" && make install && make test && make poc && make e2e
  cat "$(ls -d evals/results/*-kind | tail -1)/summary.md"
  make poc-down'

run 0.6 "vLLM CPU on kind" '
  cd "$LABS/inference-lab"
  kind get clusters | grep -qx inflab || kind create cluster --name inflab
  ARM=""; [ "$(uname -m)" = arm64 ] || [ "$(uname -m)" = aarch64 ] && ARM=1
  make vllm-cpu ${ARM:+ARM=1} && make vllm-test && make vllm-bench
  cat /tmp/bench-vllm-cpu.json'

run 0.7 "vLLM GPU (only with a GPU context: GPU_CONTEXT=<kube context>)" '
  [ -n "${GPU_CONTEXT:-}" ] || { echo "no GPU_CONTEXT set: skipped"; exit 0; }
  kubectl config use-context "$GPU_CONTEXT"
  cd "$LABS/inference-lab" && make vllm-gpu && make vllm-test REL=vllm-gpu && make vllm-bench REL=vllm-gpu
  cat /tmp/bench-vllm-gpu.json'

# ---------- report ----------
num() { local v; v=$(grep -hoE "$1" "$LOGS"/*.log 2>/dev/null | tail -1); echo "${v:-n/a}"; }
{
  echo "# Phase 0 laptop run, $DATE"
  echo
  echo "Runner: scripts/phase0.sh · host: $(uname -sm) · logs kept locally in .work/phase0-$DATE/"
  echo
  echo "| Step | Result | Time |"
  echo "|---|---|---|"
  for id in 0.1 0.2 0.3 0.4 0.4z 0.5 0.6 0.7; do echo "| $id | ${RESULT[$id]} | ${NOTE[$id]} |"; done
  echo
  echo "## Key numbers"
  echo "- OpenShell suite: $(num 'Gate: [A-Z]+ · pass [0-9]+ · fail [0-9]+ · error [0-9]+')"
  echo "- Promotion status: $(grep -hE 'may enter prod' "$LOGS/0.4.log" 2>/dev/null | tail -1)"
  echo "- Zone guardrails: $(grep -hE '\*\*Result:' "$LOGS/0.4z.log" 2>/dev/null | tail -1)"
  echo "- Substrate: $(num '[0-9]+/[0-9]+ (checks )?pass[a-z]*'); resume p95: $(num 'p95[^|]*[0-9.]+ ?ms')"
  echo "- vLLM CPU TTFT/TPOT: see bench JSON in the 0.6 section below"
  echo
  echo "## Versions"
  echo '```'; sed -n 1,12p "$LOGS/0.1.log" 2>/dev/null; cat "$LOGS/0.2.log" 2>/dev/null; echo '```'
  for id in 0.1 0.2 0.3 0.4 0.4z 0.5 0.6 0.7; do
    [ "${RESULT[$id]}" = FAIL ] || [ "$id" = 0.6 ] || [ "$id" = 0.4 ] || continue
    [ -f "$LOGS/$id.log" ] || continue
    echo; echo "## $id: last 30 lines (${RESULT[$id]})"; echo '```'; tail -30 "$LOGS/$id.log"; echo '```'
  done
  echo
  echo "## What broke and the smallest fix (Kiro fills this in)"
  echo "- "
} | sed -E 's/[0-9]{12}/<account-id>/g; s/(arn:aws:[a-z0-9-]+:[a-z0-9-]*:)[0-9]+/\1<account-id>/g' >"$REPORT"

echo; echo "report: $REPORT"
for id in 0.1 0.2 0.3 0.4 0.4z 0.5 0.6 0.7; do [ "${RESULT[$id]}" = FAIL ] && exit 1; done
exit 0
