# Running Production-Grade Kubernetes Workloads with ReplicaSets

Tested with minikube and Kubernetes v1.37.0. (TODO: confirm after the test run)

> Note: the YAML files use a fixed image tag (`nginx:1.30`) so that the examples stay repeatable.

- [Prepare the cluster](#prepare-the-cluster)
- [Create and test a ReplicaSet](#create-and-test-a-replicaset)
- [Test HA and FT](#test-ha-and-ft)
- [Scaling and Pod deletion cost](#scaling-and-pod-deletion-cost)
- [ReplicaSet as an HPA target](#replicaset-as-an-hpa-target)
- [ReplicaSet with a liveness probe](#replicaset-with-a-liveness-probe)
- [Delete a ReplicaSet](#delete-a-replicaset)
- [Spread replicas across nodes](#spread-replicas-across-nodes)
- [ReplicationController (legacy)](#replicationcontroller-legacy)
- [Clean up](#clean-up)

TODO: add the live output to each section after the test run.

## Prepare the cluster

```shell
$ minikube start --nodes=3 --kubernetes-version=v1.37.0
$ kubectl get nodes
$ kubectl apply -f ns-rs.yaml
```

## Create and test a ReplicaSet

```shell
$ kubectl apply -f nginx-replicaset-example.yaml
$ kubectl describe replicaset/nginx-replicaset-example -n rs-ns
$ kubectl get pods -n rs-ns
```

Delete a Pod:

```shell
$ kubectl delete po <pod-name> -n rs-ns
$ kubectl describe rs/nginx-replicaset-example -n rs-ns
```

Test with a bare Pod:

```shell
$ kubectl apply -f nginx-pod-bare.yaml
$ kubectl get pods -n rs-ns
$ kubectl describe rs/nginx-replicaset-example -n rs-ns
```

## Test HA and FT

```shell
$ kubectl apply -f nginx-service.yaml
$ kubectl apply -f ../Chapter07/k8sutils.yaml
$ kubectl wait --for=condition=Ready pod/k8sutils
$ kubectl exec -it k8sutils -- sh -c 'while true; do curl -s -o /dev/null -w "%{http_code}\n" --max-time 2 nginx-service.rs-ns; sleep 1; done'
```

In another console, drain a worker node that does not run the `k8sutils` Pod:

```shell
$ kubectl get po -n rs-ns -o wide
$ kubectl get po k8sutils -o wide
$ kubectl drain minikube-m03 --ignore-daemonsets
$ kubectl get po -n rs-ns -o wide
$ kubectl uncordon minikube-m03
```

## Scaling and Pod deletion cost

Set `replicas: 5` in `nginx-replicaset-example.yaml` and apply it:

```shell
$ kubectl apply -f nginx-replicaset-example.yaml
$ kubectl get pods -n rs-ns
$ kubectl annotate pod <pod-name> -n rs-ns controller.kubernetes.io/pod-deletion-cost=100
```

Set `replicas: 2` and apply it again. The annotated Pod should stay:

```shell
$ kubectl apply -f nginx-replicaset-example.yaml
$ kubectl get pods -n rs-ns
```

## ReplicaSet as an HPA target

The HPA needs Metrics Server. The live test is in Chapter 16.

```shell
$ minikube addons enable metrics-server
$ kubectl apply -f nginx-replicaset-hpa.yaml
$ kubectl get hpa -n rs-ns
```

## ReplicaSet with a liveness probe

```shell
$ kubectl apply -f nginx-replicaset-livenessprobe.yaml
$ kubectl get pods -n rs-ns
$ kubectl exec -n rs-ns <pod-name> -- rm /usr/share/nginx/html/index.html
$ kubectl describe pod/<pod-name> -n rs-ns
```

## Delete a ReplicaSet

With its Pods:

```shell
$ kubectl delete rs/nginx-replicaset-livenessprobe-example -n rs-ns
```

Without its Pods:

```shell
$ kubectl apply -f nginx-replicaset-livenessprobe.yaml
$ kubectl delete rs/nginx-replicaset-livenessprobe-example -n rs-ns --cascade=orphan
$ kubectl get pods -n rs-ns
```

## Spread replicas across nodes

```shell
$ kubectl apply -f nginx-replicaset-spread.yaml
$ kubectl get po -n rs-ns -l app=nginx-spread -o wide
```

## ReplicationController (legacy)

This example is not in the book. Use a Deployment for new workloads.

```shell
$ kubectl apply -f nginx-replicationcontroller.yaml
$ kubectl get rc -n rs-ns
$ kubectl delete rc/nginx-replicationcontroller-example -n rs-ns
```

## Clean up

```shell
$ kubectl delete namespace rs-ns
$ kubectl delete pod k8sutils
```
