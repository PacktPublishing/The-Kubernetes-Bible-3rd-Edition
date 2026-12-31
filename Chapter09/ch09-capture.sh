#!/usr/bin/env bash
# Runs every Chapter 9 snippet in book order and saves the output to ch09-output.txt.
# Run it inside the Chapter09 folder, on a fresh single-node minikube cluster.
# Not part of the book. Do not commit it.

LOG=ch09-output.txt
CTX=minikube

[ -f csi-demo.yaml ] && [ -f pv.yaml ] || { echo "Run this inside the Chapter09 folder from Chapter09_3E.zip"; exit 1; }
[ "$(kubectl config current-context 2>/dev/null)" = "$CTX" ] || { echo "The current kubectl context is not '$CTX'. Run: kubectl config use-context $CTX"; exit 1; }
[ "$(minikube profile 2>/dev/null | tail -1 | tr -d ' *')" = "$CTX" ] || { echo "The active minikube profile is not '$CTX'. Run: minikube profile $CTX"; exit 1; }
[ "$(kubectl get nodes --no-headers 2>/dev/null | wc -l | tr -d ' ')" = "1" ] || { echo "This cluster must have exactly one running node. Check: kubectl get nodes"; exit 1; }

exec > >(tee "$LOG") 2>&1

section() { printf '\n######## %s\n' "$1"; }
run()     { printf '$ %s\n' "$1"; bash -c "$1"; local rc=$?; [ $rc -eq 0 ] || echo "[exit code $rc]"; echo; }
# waits that are not in the book; they print only when they fail
quiet()   { local o; o=$(bash -c "$1" 2>&1) || printf '[WAIT FAILED] %s\n%s\n' "$1" "$o"; }
bound()   { quiet "kubectl wait --for=jsonpath='{.status.phase}'=Bound pvc/$1 -n $2 --timeout=180s"; }
ready()   { quiet "kubectl wait --for=condition=Ready pod/$1 -n $2 --timeout=300s"; }

section "00 versions"
run "minikube version"
run "kubectl version"
run "kubectl get nodes -o wide"

section "01 Introducing PersistentVolumes"
run "kubectl get persistentvolume"

section "02 Creating our first PersistentVolume object"
run "kubectl apply -f pv-hostpath.yaml"
run "kubectl describe pv pv-hostpath"
run "kubectl delete pv pv-hostpath"

section "03 Introducing PersistentVolumeClaim"
run "kubectl get persistentvolumeclaims"

section "04 Creating a Pod with a PersistentVolumeClaim object"
run "kubectl apply -f pv.yaml"
run "kubectl get pv"
run "kubectl apply -f pv-ns.yaml"
run "kubectl apply -f pvc.yaml"
bound my-hostpath-pvc pv-ns
run "kubectl get pvc -n pv-ns"
run "kubectl apply -f pod.yaml"
ready nginx pv-ns
run "kubectl get pvc,pod -n pv-ns"

section "05 Data survives the Pod"
run "kubectl exec nginx -n pv-ns -- sh -c 'echo \"Hello from the PV\" > /usr/share/nginx/html/index.html'"
run "kubectl delete pod nginx -n pv-ns"
run "kubectl apply -f pod.yaml"
run "kubectl wait --for=condition=Ready pod/nginx -n pv-ns"
run "kubectl exec nginx -n pv-ns -- cat /usr/share/nginx/html/index.html"

section "06 PersistentVolumes are not namespaced"
run "kubectl api-resources --namespaced=false |grep -i volume"

section "07 Updating a reclaim policy"
run "kubectl delete pod nginx -n pv-ns"
run "kubectl delete pvc my-hostpath-pvc -n pv-ns"
sleep 5
run "kubectl get pv"
run "kubectl patch pv/my-hostpath-pv -p '{\"spec\":{\"persistentVolumeReclaimPolicy\":\"Delete\"}}'"
sleep 10
run "kubectl get pv"

section "08 Introducing StorageClasses"
run "kubectl get sc"

section "09 Dynamic provisioning"
run "kubectl create ns dynamicstorage"
run "kubectl apply -f pvc-dynamic.yaml -n dynamicstorage"
bound my-dynamic-hostpath-pvc dynamicstorage
run "kubectl get pod,pvc,pv -n dynamicstorage"
run "kubectl apply -f pod-with-dynamic-pvc.yaml -n dynamicstorage"
ready nginx-dynamic-storage dynamicstorage
run "kubectl get pod -n dynamicstorage"
run "kubectl delete po nginx-dynamic-storage -n dynamicstorage"
run "kubectl delete pvc my-dynamic-hostpath-pvc -n dynamicstorage"
sleep 10
run "kubectl get pod,pvc,pv -n dynamicstorage"

section "10 Trying a real CSI driver on minikube"
run "minikube addons enable volumesnapshots"
run "minikube addons enable csi-hostpath-driver"
sleep 10
quiet "kubectl wait --for=condition=Ready pod --all -n kube-system --timeout=300s"
run "kubectl get sc"
run "kubectl get csidrivers"
run "kubectl get pods -n kube-system | grep csi"
run "kubectl apply -f csi-demo.yaml"
bound csi-pvc dynamicstorage
ready csi-writer dynamicstorage
sleep 3
run "kubectl get pvc,pod -n dynamicstorage"
run "kubectl exec csi-writer -n dynamicstorage -- cat /data/log.txt"

section "11 Ephemeral volumes"
run "kubectl apply -f pod-generic-ephemeral.yaml"
ready scratch-demo dynamicstorage
run "kubectl get pvc -n dynamicstorage"
run "kubectl delete pod scratch-demo -n dynamicstorage"
sleep 10
run "kubectl get pvc -n dynamicstorage"

section "12 Volume cloning"
run "kubectl delete pod csi-writer -n dynamicstorage"
run "kubectl apply -f pv-cloning.yaml"
bound cloned-pvc dynamicstorage
run "kubectl get pvc -n dynamicstorage"

section "13 Volume snapshots"
run "kubectl apply -f volume-snapshot.yaml"
quiet "kubectl wait --for=jsonpath='{.status.readyToUse}'=true volumesnapshot/csi-pvc-snapshot -n dynamicstorage --timeout=180s"
run "kubectl get volumesnapshot -n dynamicstorage"
run "kubectl apply -f pvc-from-snapshot.yaml"
bound restored-pvc dynamicstorage
run "kubectl get pvc -n dynamicstorage"

section "14 Expanding a PVC"
run "kubectl patch sc csi-hostpath-sc -p '{\"allowVolumeExpansion\":true}'"
run "kubectl apply -f csi-demo.yaml"
ready csi-writer dynamicstorage
run "kubectl patch pvc csi-pvc -n dynamicstorage -p '{\"spec\":{\"resources\":{\"requests\":{\"storage\":\"2Gi\"}}}}'"
quiet "kubectl wait --for=jsonpath='{.status.capacity.storage}'=2Gi pvc/csi-pvc -n dynamicstorage --timeout=180s"
run "kubectl get pvc csi-pvc -n dynamicstorage"

section "15 Unused PVCs and troubleshooting commands"
sleep 30
run "kubectl get pvc -A -o custom-columns='NS:.metadata.namespace,NAME:.metadata.name,UNUSED:.status.conditions[?(@.type==\"Unused\")].status'"
run "kubectl get volumeattachments"
run "kubectl get csidrivers,csinodes"
run "kubectl describe pvc csi-pvc -n dynamicstorage"

section "16 CHECKS ONLY, not for the book"
cat > /tmp/ch09-check.yaml <<'Y'
apiVersion: v1
kind: Pod
metadata: {name: check, namespace: dynamicstorage}
spec:
  containers:
    - name: c
      image: busybox:1.37
      command: ["sleep", "3600"]
      volumeMounts:
        - {name: a, mountPath: /clone}
        - {name: b, mountPath: /restore}
  volumes:
    - {name: a, persistentVolumeClaim: {claimName: cloned-pvc}}
    - {name: b, persistentVolumeClaim: {claimName: restored-pvc}}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata: {name: selector-check, namespace: dynamicstorage}
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: csi-hostpath-sc
  selector: {matchLabels: {env: prod}}
  resources: {requests: {storage: 1Gi}}
Y
run "kubectl apply -f /tmp/ch09-check.yaml"
ready check dynamicstorage
run "kubectl exec check -n dynamicstorage -- sh -c 'cat /clone/log.txt; echo ---; cat /restore/log.txt'"
sleep 10
run "kubectl describe pvc selector-check -n dynamicstorage"
run "kubectl delete -f /tmp/ch09-check.yaml"
for f in gce-pd-sc.yaml storageclass-expandable.yaml volumeattributesclass.yaml pv-nfs.yaml pv-block.yaml nginx-pod-nfs-volume.yaml nginx-pod-fiberchannel.yaml; do
  run "kubectl apply --dry-run=server -f $f"
done

section "17 Clean up"
run "kubectl delete ns dynamicstorage pv-ns"
run "kubectl get pv"

section "DONE"
echo "Problems found: $(grep -cE '^\[(exit code|WAIT FAILED)' "$LOG")"
echo "Send this file: $PWD/$LOG"
