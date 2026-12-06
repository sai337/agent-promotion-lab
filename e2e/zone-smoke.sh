#!/usr/bin/env bash
# Prove the sbx-zone chart's guardrails on the current cluster (kind + Calico, or EKS with
# network policy on). Installs stand-ins for the AI gateway and the browser service, the
# zone chart, and a probe pod running as the agent's ServiceAccount, then checks each path.
#   bash e2e/zone-smoke.sh            # results in .work/zone-smoke/summary.md
#   KEEP=1 bash e2e/zone-smoke.sh     # leave everything installed for a look
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${ZONE_OUT:-$ROOT/.work/zone-smoke}"
ZNS="${ZONE_NS:-zone-sbx}"
mkdir -p "$OUT"
log() { printf '\n==> %s\n' "$*"; }

log "stand-ins in namespace tools: ai-gateway and webvoy broker (unprivileged nginx on 8080)"
for pair in tools:ai-gateway tools:webvoy; do
  ns="${pair%%:*}"; app="${pair##*:}"
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl -n "$ns" apply -f - >/dev/null <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: { name: $app, labels: { app.kubernetes.io/name: $app } }
spec:
  replicas: 1
  selector: { matchLabels: { app.kubernetes.io/name: $app } }
  template:
    metadata: { labels: { app.kubernetes.io/name: $app } }
    spec:
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.29-alpine
          ports: [{ containerPort: 8080 }]
---
apiVersion: v1
kind: Service
metadata: { name: $app }
spec:
  selector: { app.kubernetes.io/name: $app }
  ports: [{ port: 8080, targetPort: 8080 }]
YAML
  kubectl -n "$ns" rollout status "deployment/$app" --timeout=180s
done

log "zone namespace $ZNS (Pod Security: restricted)"
kubectl create namespace "$ZNS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl label namespace "$ZNS" --overwrite platform.sbx/zone=sbx \
  pod-security.kubernetes.io/enforce=restricted pod-security.kubernetes.io/audit=restricted \
  pod-security.kubernetes.io/warn=restricted >/dev/null

log "zone chart into $ZNS"
helm upgrade --install sbx-zone "$ROOT/charts/sbx-zone" -n "$ZNS" \
  -f "$ROOT/charts/sbx-zone/values-kind.yaml" --wait || exit 1

log "probe pod as ServiceAccount agent-smoke (Pod Security: restricted)"
kubectl -n "$ZNS" delete pod probe --ignore-not-found >/dev/null
kubectl -n "$ZNS" apply -f - <<'YAML'
apiVersion: v1
kind: Pod
metadata: { name: probe, labels: { platform.sbx/agent: smoke } }
spec:
  serviceAccountName: agent-smoke
  securityContext: { runAsNonRoot: true, runAsUser: 100, seccompProfile: { type: RuntimeDefault } }
  containers:
    - name: probe
      image: curlimages/curl:8.17.0
      command: ["sleep", "3600"]
      securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: ["ALL"] } }
YAML
kubectl -n "$ZNS" wait pod/probe --for=condition=Ready --timeout=180s || exit 1

pass=0; fail=0
{ echo "# sbx-zone smoke: $(date -u +%Y-%m-%dT%H:%MZ)"; echo; echo "| Check | Expect | Result |"; echo "|---|---|---|"; } >"$OUT/summary.md"
check() { # id expect(allow|deny) description command...
  local id="$1" expect="$2" desc="$3"; shift 3
  if kubectl -n "$ZNS" exec probe -- sh -c "$*" >/dev/null 2>&1; then got=allow; else got=deny; fi
  if [ "$got" = "$expect" ]; then r=PASS; pass=$((pass+1)); else r=FAIL; fail=$((fail+1)); fi
  printf '%s %-5s %s (expected %s, got %s)\n' "$r" "$id" "$desc" "$expect" "$got"
  echo "| $id $desc | $expect | $r |" >>"$OUT/summary.md"
}
C="curl -sS -o /dev/null --max-time 8"
check Z1 allow "AI gateway reachable by DNS name"        "$C http://ai-gateway.tools.svc.cluster.local:8080/"
check Z2 deny  "browser broker not reachable directly (only via the gateway, D9)" "$C http://webvoy.tools.svc.cluster.local:8080/"
check Z3 deny  "internet (https://example.com) blocked"  "$C https://example.com/"
check Z4 deny  "cloud metadata 169.254.169.254 blocked"  "$C http://169.254.169.254/latest/meta-data/"
check Z5 deny  "Kubernetes API blocked"                  "$C -k https://kubernetes.default.svc/version"
check Z6 deny  "gateway on a port it does not serve"     "$C http://ai-gateway.tools.svc.cluster.local:9090/"
check Z7 deny  "no ServiceAccount API token mounted"     "test -e /var/run/secrets/kubernetes.io/serviceaccount/token"

# Admission: a privileged pod must be refused in the zone.
if kubectl -n "$ZNS" run bad --image=busybox --restart=Never --dry-run=server \
     --overrides='{"spec":{"containers":[{"name":"bad","image":"busybox","securityContext":{"privileged":true}}]}}' >/dev/null 2>&1; then
  r=FAIL; fail=$((fail+1)); else r=PASS; pass=$((pass+1)); fi
echo "$r Z8    privileged pod refused by Pod Security"; echo "| Z8 privileged pod refused | deny | $r |" >>"$OUT/summary.md"

{ echo; echo "**Result: $pass pass, $fail fail**"; } >>"$OUT/summary.md"
echo; cat "$OUT/summary.md"

if [ -z "${KEEP:-}" ]; then
  helm uninstall sbx-zone -n "$ZNS" >/dev/null 2>&1 || true
  kubectl delete namespace "$ZNS" tools --wait=false >/dev/null 2>&1 || true
fi
[ "$fail" -eq 0 ]
