#!/usr/bin/env bash
#
# verify-chapter04.sh -- run every command shown in Chapter 4 and print its
# output, so the manuscript's transcripts can be checked against a live cluster.
#
# Usage:
#   kind create cluster --config ../Chapter02/kind-architecture-cluster.yaml \
#       --image kindest/node:v1.36.1
#   ./verify-chapter04.sh 2>&1 | tee chapter04-verification.txt
#
# Safe to run repeatedly. Everything it creates is removed at the end unless
# KEEP=1 is set. It refuses to run against a context that is not a kind cluster
# unless ALLOW_ANY_CONTEXT=1 is set, so it cannot be pointed at production by
# accident.

set -uo pipefail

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
  kubectl delete -f naive-pod.yaml -f hardened-pod.yaml -f probe-demo.yaml \
    -f qos-classes.yaml -f indexed-job.yaml -f resilient-batch-job.yaml \
    -f nightly-cronjob.yaml -f graceful-termination.yaml \
    --ignore-not-found --wait=false >/dev/null 2>&1
  kubectl delete pod distroless --ignore-not-found --wait=false >/dev/null 2>&1
  echo "done"
}
trap cleanup EXIT

banner "CLUSTER VERSION"
run kubectl version

# ------------------------------------------------------ 4.1 QoS and Pod design
banner "4.1 QOS CLASSES: WHO DIES FIRST"
run kubectl apply -f naive-pod.yaml
run kubectl apply -f qos-classes.yaml
sleep 5
echo
for p in naive qos-besteffort qos-burstable qos-guaranteed; do
  printf '%-16s -> %s\n' "$p" "$(kubectl get pod $p -o jsonpath='{.status.qosClass}' 2>/dev/null)"
done
echo
echo "--- the naive Pod is BestEffort: first evicted, invisible to scheduler accounting ---"

banner "4.1 THE HARDENED POD"
run kubectl apply -f hardened-pod.yaml
kubectl wait --for=condition=Ready pod/hardened --timeout=180s
run kubectl get pod hardened -o wide
echo
echo "--- QoS class ---"
kubectl get pod hardened -o jsonpath='{.status.qosClass}'; echo
echo
echo "--- conditions: the node-side startup progress bar (see Chapter 2) ---"
kubectl get pod hardened -o jsonpath='{range .status.conditions[*]}{.type}{"\t"}{.status}{"\n"}{end}'

# ------------------------------------------------------------------ 4.2 Probes
banner "4.2 WATCHING A LIVENESS PROBE RESTART A CONTAINER"
run kubectl apply -f probe-demo.yaml
echo "waiting ~60s for the probe to start failing..."
sleep 60
run kubectl get pod probe-demo
echo
echo "--- 'Unhealthy' followed by 'Killing' is the signature of a liveness restart ---"
kubectl describe pod probe-demo | grep -A8 "Events:"
echo
echo "--- the actual error is in the PREVIOUS container's logs ---"
kubectl logs probe-demo --previous 2>&1 | tail -5

# ------------------------------------------------- 4.3 Ephemeral containers
banner "4.3 EPHEMERAL CONTAINERS: DEBUGGING AN IMAGE WITH NO SHELL"
run kubectl run distroless --image=registry.k8s.io/pause:3.10.2
kubectl wait --for=condition=Ready pod/distroless --timeout=120s
echo
echo "--- kubectl exec fails: there is no shell in the image ---"
kubectl exec -it distroless -- sh 2>&1 | head -3
echo
echo "--- kubectl debug injects one into the running Pod, no restart ---"
kubectl debug distroless --image=busybox:1.37 --target=distroless \
  --profile=general -- ps aux 2>&1 | head -10
echo
echo "--- the ephemeral container is recorded on the Pod for its lifetime ---"
kubectl get pod distroless -o jsonpath='{.spec.ephemeralContainers[*].name}'; echo
echo
echo "--- the Pod was NOT restarted (RESTARTS should be 0) ---"
kubectl get pod distroless

# -------------------------------------------------------- 4.4 Jobs & CronJobs
banner "4.4 INDEXED JOB: STATIC WORK PARTITIONING"
run kubectl apply -f indexed-job.yaml
echo "waiting for completion..."
kubectl wait --for=condition=Complete job/shard-report --timeout=300s 2>&1 | tail -2
run kubectl get job shard-report
echo
echo "--- each Pod got a unique JOB_COMPLETION_INDEX ---"
kubectl get pods -l batch.kubernetes.io/job-name=shard-report \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.annotations.batch\.kubernetes\.io/job-completion-index}{"\n"}{end}' \
  | sort -k2 -n
echo
echo "--- per-index status ---"
kubectl get job shard-report -o jsonpath='completed: {.status.completedIndexes}{"\n"}failed: {.status.failedIndexes}{"\n"}'

banner "4.4 POD FAILURE POLICY"
run kubectl apply -f resilient-batch-job.yaml
kubectl wait --for=condition=Complete job/resilient-batch --timeout=300s 2>&1 | tail -2
run kubectl get job resilient-batch
echo
echo "--- the policy that keeps disruptions from consuming the retry budget ---"
kubectl get job resilient-batch -o jsonpath='{.spec.podFailurePolicy}' | head -c 400; echo

banner "4.4 CRONJOB"
run kubectl apply -f nightly-cronjob.yaml
run kubectl get cronjob nightly-reconcile
echo
echo "--- timeZone is set, so the schedule does not follow the controller's zone ---"
kubectl get cronjob nightly-reconcile \
  -o jsonpath='schedule: {.spec.schedule}{"\n"}timeZone: {.spec.timeZone}{"\n"}concurrencyPolicy: {.spec.concurrencyPolicy}{"\n"}'

# ------------------------------------------------------- 4.5 Graceful shutdown
banner "4.5 GRACEFUL TERMINATION"
run kubectl apply -f graceful-termination.yaml
kubectl wait --for=condition=Available deployment/racy-web --timeout=180s
kubectl wait --for=condition=Available deployment/graceful-web --timeout=180s
echo
echo "--- racy-web: default grace period, no preStop ---"
kubectl get deployment racy-web -o jsonpath='terminationGracePeriodSeconds: {.spec.template.spec.terminationGracePeriodSeconds}{"\n"}preStop: {.spec.template.spec.containers[0].lifecycle}{"\n"}'
echo
echo "--- graceful-web: preStop delay covering endpoint propagation ---"
kubectl get deployment graceful-web -o jsonpath='terminationGracePeriodSeconds: {.spec.template.spec.terminationGracePeriodSeconds}{"\n"}preStop: {.spec.template.spec.containers[0].lifecycle.preStop.exec.command}{"\n"}'
echo
echo "--- watch a Pod go Terminating (the concurrent window is in here) ---"
POD=$(kubectl get pods -l app=graceful-web -o jsonpath='{.items[0].metadata.name}')
kubectl delete pod "$POD" --wait=false
timeout 20 kubectl get pod "$POD" --watch 2>/dev/null | head -5

banner "4.5 POD DELETION COST"
echo "Deletion cost governs ReplicaSet SCALE-DOWN ordering only --"
echo "not eviction (QoS), not preemption (priority), not drains (PDB)."
RS=$(kubectl get rs -l app=racy-web -o jsonpath='{.items[0].metadata.name}')
for p in $(kubectl get pods -l app=racy-web -o jsonpath='{.items[*].metadata.name}'); do
  kubectl annotate pod "$p" controller.kubernetes.io/pod-deletion-cost=10 --overwrite >/dev/null
done
# Mark one Pod as cheap to delete; it should be the one removed on scale-down.
VICTIM=$(kubectl get pods -l app=racy-web -o jsonpath='{.items[0].metadata.name}')
run kubectl annotate pod "$VICTIM" controller.kubernetes.io/pod-deletion-cost=-100 --overwrite
echo "scaling racy-web to 1 replica; expecting $VICTIM to be removed first"
kubectl scale deployment racy-web --replicas=1
sleep 10
run kubectl get pods -l app=racy-web
echo "(best-effort: the annotation is a preference, not a guarantee)"

banner "VERIFICATION COMPLETE"
