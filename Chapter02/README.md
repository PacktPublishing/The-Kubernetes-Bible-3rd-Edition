# Chapter 2 — Kubernetes Architecture: From Images to Running Pods

Companion files for Chapter 2 of *The Kubernetes Bible, Third Edition*.

The chapter follows one workload from a container image in a registry to running
containers on a node. These manifests exist to make three of those stages
observable: **admission**, **scheduling**, and **node-side startup**.

Tested against Kubernetes **v1.36.1**.

## Contents

| File | Purpose |
|------|---------|
| `kind-architecture-cluster.yaml` | Three-node kind cluster (1 control plane, 2 workers) used throughout the chapter |
| `hardened-namespace.yaml` | Namespace with Pod Security Admission enforcing the `restricted` standard |
| `rejected-pod.yaml` | An ordinary Pod that PSA refuses — stops at **admission**, never persisted |
| `accepted-pod.yaml` | The same workload, made compliant — admitted and runs |
| `impossible-pod.yaml` | A Pod requesting 500 CPUs — passes admission, stops at **scheduling** |
| `require-cost-center-policy.yaml` | `ValidatingAdmissionPolicy` + binding: CEL policy requiring a `cost-center` label |
| `verify-chapter02.sh` | Runs every command shown in the chapter and prints its output |

## Creating the cluster

```shell
kind create cluster --config kind-architecture-cluster.yaml \
    --image kindest/node:v1.36.1
```

Two workers matter: with a single node, scheduling decisions are predetermined
and the scheduler's behaviour is invisible.

## The three-symptom exercise

The point of `rejected-pod.yaml`, `impossible-pod.yaml`, and a Pod with a
bad image tag is that all three look identical to a user — "my Pod isn't
running" — and stop at three different stages:

```shell
# Stage 6, admission. The object is never created.
kubectl apply -f hardened-namespace.yaml
kubectl apply -f rejected-pod.yaml          # Forbidden
kubectl get pods -n hardened                # nothing there

# Stage 9, scheduling. The object exists but has no node.
kubectl apply -f impossible-pod.yaml        # created
kubectl get pod impossible                  # Pending
kubectl describe pod impossible | tail -5   # FailedScheduling, with reasons

# Stage 10, node realization. It has a node and a sandbox, but no image.
kubectl run badimage --image=nginx:this-tag-does-not-exist
kubectl get pod badimage                    # ImagePullBackOff
```

(Stage numbers refer to *Table 2.1* in the chapter.)

Three symptoms, three stages, three completely different fixes.

## Testing admission policy safely

`--dry-run=server` runs authentication, authorization, and the full admission
chain, then discards the object instead of persisting it. It is the safest way
to test a policy against real manifests:

```shell
kubectl apply -f rejected-pod.yaml --dry-run=server
```

## Verification script

`verify-chapter02.sh` reproduces every transcript in the chapter:

```shell
./verify-chapter02.sh 2>&1 | tee chapter02-verification.txt
```

It refuses to run against a context whose name does not start with `kind-`
(override with `ALLOW_ANY_CONTEXT=1` only on a disposable cluster), and it
deletes everything it created on exit unless you set `KEEP=1`.

## Cleanup

```shell
kind delete cluster --name kbible-arch
```
