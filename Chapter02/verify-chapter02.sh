#!/usr/bin/env bash
#
# verify-chapter02.sh -- run every command shown in Chapter 2 and print its
# output, so the manuscript's transcripts can be checked against a live cluster.
#
# Usage:
#   kind create cluster --config kind-architecture-cluster.yaml \
#       --image kindest/node:v1.36.1
#   ./verify-chapter02.sh 2>&1 | tee chapter02-verification.txt
#
# Safe to run repeatedly. Everything it creates is removed at the end unless
# KEEP=1 is set. It refuses to run against a context that is not a kind cluster
# unless ALLOW_ANY_CONTEXT=1 is set, so it cannot be pointed at production by
# accident.

set -uo pipefail

NS_HARDENED="hardened"
KEEP="${KEEP:-0}"

run() {
  printf '\n\033[1m$ %s\033[0m\n' "$*"
  "$@"
}

banner() {
  printf '\n\n========== %s ==========\n' "$1"
}

# ---------------------------------------------------------------- guardrails
CONTEXT="$(kubectl config current-context 2>/dev/null || true)"
if [[ -z "$CONTEXT" ]]; then
  echo "No current kubectl context. Aborting." >&2
  exit 1
fi
if [[ "$CONTEXT" != kind-* && "${ALLOW_ANY_CONTEXT:-0}" != "1" ]]; then
  echo "Current context is '$CONTEXT', which is not a kind cluster." >&2
  echo "This script creates and deletes objects. Re-run with ALLOW_ANY_CONTEXT=1" >&2
  echo "only if you are certain this cluster is disposable." >&2
  exit 1
fi
echo "Verifying against context: $CONTEXT"

cleanup() {
  [[ "$KEEP" == "1" ]] && { echo "KEEP=1 set; leaving objects in place."; return; }
  banner "CLEANUP"
  kubectl delete pod demo tracer impossible --ignore-not-found --wait=false >/dev/null 2>&1
  kubectl delete namespace "$NS_HARDENED" --ignore-not-found --wait=false >/dev/null 2>&1
  kubectl delete -f require-cost-center-policy.yaml --ignore-not-found >/dev/null 2>&1
  echo "done"
}
trap cleanup EXIT

# --------------------------------------------------- 2.x cluster and versions
banner "CLUSTER AND COMPONENT VERSIONS"
run kubectl version
run kubectl get nodes -o wide
echo
echo "--- container runtime reported by each node (the CRI implementation) ---"
kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.nodeInfo.containerRuntimeVersion}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}'
echo
echo "--- control plane static Pod images (etcd version lives here) ---"
kubectl get pods -n kube-system -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.containers[*].image}{"\n"}{end}' | sort

# ----------------------------------------------- 2.x API server health checks
banner "API SERVER HEALTH ENDPOINTS"
run kubectl get --raw '/livez?verbose'
echo
echo "--- /statusz and /flagz (Kubernetes v1.36+; may be gated) ---"
kubectl get --raw '/statusz' 2>&1 | head -8
kubectl get --raw '/flagz'   2>&1 | head -8

# ------------------------------------------------------- 2.x request lifecycle
banner "REQUEST LIFECYCLE: AUTHORIZATION"
run kubectl auth can-i create pods
run kubectl auth can-i delete nodes
run kubectl auth can-i create deployments --namespace production \
    --as system:serviceaccount:ci:deployer

banner "REQUEST LIFECYCLE: THE RAW HTTP REQUEST (-v=8)"
echo "(truncated to the first 30 lines)"
kubectl run demo --image=nginx:1.29 -v=8 2>&1 | head -30

banner "REQUEST LIFECYCLE: SERVER-SIDE DRY RUN"
echo "Runs authn + authz + full admission chain, persists nothing:"
run kubectl apply -f impossible-pod.yaml --dry-run=server

# ------------------------------------------------------- 2.x default admission
banner "DEFAULT-ENABLED ADMISSION PLUGINS"
echo "On kind the API server is a static Pod; read its flags directly:"
kubectl get pod -n kube-system -l component=kube-apiserver \
  -o jsonpath='{.items[0].spec.containers[0].command}' 2>/dev/null \
  | tr ',' '\n' | grep -i admission || echo "(none set explicitly -- defaults apply)"

# --------------------------------------------- 2.x admission: PSA accept/reject
banner "ADMISSION: POD SECURITY ADMISSION REJECTS"
run kubectl apply -f hardened-namespace.yaml
echo
echo "--- a non-compliant Pod: expect Forbidden at admission ---"
kubectl apply -f rejected-pod.yaml
echo
echo "--- proof it was never persisted ---"
run kubectl get pods -n "$NS_HARDENED"

banner "ADMISSION: THE COMPLIANT POD IS ACCEPTED"
run kubectl apply -f accepted-pod.yaml
kubectl wait --for=condition=Ready pod/accepted-pod -n "$NS_HARDENED" --timeout=120s
run kubectl get pod accepted-pod -n "$NS_HARDENED" -o wide

# ------------------------------------------------ 2.x admission: CEL policy
banner "ADMISSION: CEL VALIDATINGADMISSIONPOLICY"
run kubectl apply -f require-cost-center-policy.yaml
kubectl create namespace vap-demo --dry-run=client -o yaml \
  | kubectl label --local -f - governance=enforced -o yaml \
  | kubectl apply -f -
echo
echo "--- Deployment WITHOUT cost-center: expect Deny ---"
kubectl create deployment no-label --image=nginx:1.29 -n vap-demo
echo
echo "--- Deployment WITH cost-center: expect success ---"
kubectl create deployment with-label --image=nginx:1.29 -n vap-demo --dry-run=client -o yaml \
  | kubectl label --local -f - cost-center=platform -o yaml \
  | kubectl apply -f -
kubectl delete namespace vap-demo --wait=false >/dev/null 2>&1

# -------------------------------------------------------------- 2.x scheduling
banner "SCHEDULING: A SUCCESSFUL PLACEMENT"
kubectl wait --for=jsonpath='{.spec.nodeName}' pod/demo --timeout=60s >/dev/null 2>&1
run kubectl get pod demo -o wide
echo
run kubectl describe pod demo
echo

banner "SCHEDULING: AN IMPOSSIBLE PLACEMENT"
run kubectl apply -f impossible-pod.yaml
sleep 10
run kubectl get pod impossible
echo
echo "--- the scheduler explains its filtering, node class by node class ---"
kubectl describe pod impossible | tail -8

# --------------------------------------------------------- 2.x pod conditions
banner "POD CONDITIONS: A PROGRESS BAR FOR NODE-SIDE STARTUP"
run kubectl get pod demo -o jsonpath='{range .status.conditions[*]}{.type}{"\t"}{.status}{"\n"}{end}'

# ----------------------------------------------------- 2.x full lifecycle trace
banner "FULL LIFECYCLE TRACE"
kubectl delete pod tracer --ignore-not-found >/dev/null 2>&1
echo "$ kubectl run tracer --image=nginx:1.29 && kubectl get pod tracer --watch"
kubectl run tracer --image=nginx:1.29
timeout 90 kubectl get pod tracer --watch &
WATCH_PID=$!
kubectl wait --for=condition=Ready pod/tracer --timeout=90s >/dev/null 2>&1
sleep 2
kill "$WATCH_PID" 2>/dev/null
wait "$WATCH_PID" 2>/dev/null
echo
echo "--- events: every line is one component reporting its step ---"
kubectl describe pod tracer | grep -A8 Events

banner "VERIFICATION COMPLETE"
