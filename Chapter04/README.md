# Chapter 4 — Running Production-Grade Kubernetes Workloads

Companion files for Chapter 4 of *The Kubernetes Bible, Third Edition*.

The chapter takes one ordinary application and hardens it progressively. These
manifests are the before-and-after pairs that make each step observable.

Tested against Kubernetes **v1.36.1**.

## Contents

| File | Purpose |
|------|---------|
| `naive-pod.yaml` | The Pod most tutorials teach — `BestEffort`, mutable tag, no probes |
| `hardened-pod.yaml` | The same workload written for production. The chapter's reference spec |
| `qos-classes.yaml` | Three Pods, three QoS classes — who gets evicted first |
| `probe-demo.yaml` | A liveness probe killing and restarting a container, live |
| `indexed-job.yaml` | Indexed Job: work partitioning with no queue, per-index retries |
| `resilient-batch-job.yaml` | `podFailurePolicy` — stop burning retries on preemptions |
| `nightly-cronjob.yaml` | CronJob with the four fields that prevent the usual problems |
| `graceful-termination.yaml` | The termination race, and the `preStop` fix, side by side |
| `pod-disruption-budget.yaml` | How many replicas a drain may take at once |
| `verify-chapter04.sh` | Runs every command shown in the chapter and prints its output |

## The four before/after pairs

Each pair isolates one production failure.

### 1. Resource declaration → eviction order

```shell
kubectl apply -f naive-pod.yaml -f qos-classes.yaml
kubectl get pod naive -o jsonpath='{.status.qosClass}'          # BestEffort
kubectl get pod qos-guaranteed -o jsonpath='{.status.qosClass}' # Guaranteed
```

Omitting four lines of `resources` volunteers your workload to be the first
thing killed under memory pressure.

### 2. Probes → restart storms

```shell
kubectl apply -f probe-demo.yaml
kubectl get pod probe-demo --watch          # RESTARTS climbs
kubectl describe pod probe-demo | grep -A6 Events
```

`Unhealthy` followed by `Killing` is the signature of a liveness restart. Seeing
that pair across many Pods at once means a shared dependency is in a liveness
probe where it does not belong.

### 3. Ephemeral containers → debugging images with no shell

```shell
kubectl run distroless --image=registry.k8s.io/pause:3.10.2
kubectl exec -it distroless -- sh                    # fails: no shell
kubectl debug -it distroless --image=busybox:1.37 \
    --target=distroless --profile=general            # works
```

Nothing restarts, and the state you came to inspect is still there.

### 4. Graceful termination → deploy-time 502s

```shell
kubectl apply -f graceful-termination.yaml
# generate load against racy-web, then:
kubectl rollout restart deployment/racy-web       # count failed requests
kubectl rollout restart deployment/graceful-web   # should be zero
```

This is the exercise that most directly changes how you write manifests. Full
procedure in the comments at the top of `graceful-termination.yaml`.

## Which mechanism controls which removal

The single most useful table in the chapter, repeated here because it is the
thing people most often get wrong:

| Scenario | Governed by | Lever |
|----------|-------------|-------|
| ReplicaSet scales down | Deletion cost, node replica count, age | `controller.kubernetes.io/pod-deletion-cost` |
| Node out of memory/disk | **QoS class**, then usage above requests | `requests` / `limits` |
| Scheduler needs room | **Pod priority** | `priorityClassName` |
| Node drained | **PodDisruptionBudget** | a `PodDisruptionBudget` |
| Over memory limit | Kernel OOM killer | `limits.memory` (no grace period) |

Pod deletion cost governs *only* the first row. It is routinely — and
incorrectly — reached for to solve the other four.

## Verification script

```shell
./verify-chapter04.sh 2>&1 | tee chapter04-verification.txt
```

It refuses to run against a context whose name does not start with `kind-`
(override with `ALLOW_ANY_CONTEXT=1` only on a disposable cluster), and deletes
everything it created on exit unless you set `KEEP=1`.

## Feature gate requirements

Most of the chapter runs on a default cluster. These do not:

| Feature | Status in v1.36 | Notes |
|---------|-----------------|-------|
| Per-container `restartPolicy` / `restartPolicyRules` | beta since v1.35, on by default | |
| `RestartAllContainers` action | beta since v1.36, on by default | |
| Configurable CrashLoopBackOff max | beta since v1.35 | kubelet config, not Pod spec |
| Custom stop signals (`lifecycle.stopSignal`) | **alpha** since v1.33 | off by default |
| Pod-level resources (`spec.resources`) | beta since v1.34, on by default | |
