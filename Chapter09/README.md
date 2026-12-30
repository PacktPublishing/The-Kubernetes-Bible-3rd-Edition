# Persistent Storage in Kubernetes

## Volumes

```shell
$ kubectl apply -f nginx-configmap.yaml
configmap/nginx-hello created
$ kubectl apply -f nginx-pod.yaml
pod/nginx-hello created

$ kubectl get pod,cm
NAME              READY   STATUS    RESTARTS   AGE
pod/nginx-hello   1/1     Running   0          7m26s

NAME                         DATA   AGE
configmap/kube-root-ca.crt   1      7d17h
configmap/nginx-hello        2      7m31s
```

```shell
$ kubectl exec -t pod/nginx-hello -- ls -al /usr/share/nginx/html/hello/
total 12
drwxrwxrwx 3 root root 4096 Sep  7 21:19 .
drwxr-xr-x 1 root root 4096 Sep  7 21:20 ..
drwxr-xr-x 2 root root 4096 Sep  7 21:19 ..2024_09_07_21_19_53.724649770
lrwxrwxrwx 1 root root   31 Sep  7 21:19 ..data -> ..2024_09_07_21_19_53.724649770
lrwxrwxrwx 1 root root   18 Sep  7 21:19 hello1.html -> ..data/hello1.html
lrwxrwxrwx 1 root root   18 Sep  7 21:19 hello2.html -> ..data/hello2.html
```

```shell
$ kubectl port-forward nginx-hello 8080:80
Forwarding from 127.0.0.1:8080 -> 80
Forwarding from [::1]:8080 -> 80
```

On a second terminal

```shell
$ curl 127.0.0.1:8080/hello/hello1.html
<html>
  hello world 1
</html>

$ curl 127.0.0.1:8080/hello/hello2.html
<html>
  hello world 2
</html>
```

```shell
...
  containers:
    - name: nginx
      image: nginx:1.30
      ports:
        - containerPort: 80
      volumeMounts:
        - name: nfs-volume
          mountPath: "/usr/share/nginx/html/hello"
  volumes:
    - name: nfs-volume
      nfs:
        server: nfs.corp.mycompany.org
        path: /k8s-nginx-hello
        readOnly: true
```

## Introducing PersistentVolumes

```shell
$ kubectl get persistentvolume
No resource found

$ kubectl get persistentvolumes
No resource found

$ kubectl get pv
No resource found
```

```shell
$ kubectl apply -f pv-hostpath.yaml
persistentvolume/pv-hostpath created

$ kubectl describe pv pv-hostpath
Name:            pv-hostpath
Labels:          type=local
Annotations:     <none>
Finalizers:      [kubernetes.io/pv-protection]
StorageClass:    manual
Status:          Available
Claim:
Reclaim Policy:  Retain
Access Modes:    RWO
VolumeMode:      Filesystem
Capacity:        1Gi
Node Affinity:   <none>
Message:
Source:
    Type:          HostPath (bare host directory volume)
    Path:          /mnt/data
    HostPathType:
Events:            <none>
```

```shell
$ kubectl delete pv pv-hostpath
persistentvolume "pv-hostpath" deleted
```

```shell
$ kubectl apply -f pv.yaml
persistentvolume/my-hostpath-pv created

$ kubectl get pv
NAME             CAPACITY   ACCESS MODES   RECLAIM POLICY   STATUS      CLAIM   STORAGECLASS   VOLUMEATTRIBUTESCLASS   REASON   AGE
my-hostpath-pv   1Gi        RWO            Retain           Available           slow           <unset>                          52s
```

Create a namespace

```shell
$ kubectl apply -f pv-ns.yaml
namespace/pv-ns created
```

```shell
$ kubectl apply -f pvc.yaml
persistentvolumeclaim/my-hostpath-pvc created

$ kubectl get pvc -n pv-ns
NAME              STATUS   VOLUME           CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
my-hostpath-pvc   Bound    my-hostpath-pv   1Gi        RWO            slow           <unset>                 13s
```

```shell
$ kubectl get persistentvolumeclaims
No resources found in default namespace
```

```shell
$ kubectl apply -f pod.yaml
pod/nginx created

$ kubectl get pvc,pod -n pv-ns
NAME                                    STATUS   VOLUME           CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
persistentvolumeclaim/my-hostpath-pvc   Bound    my-hostpath-pv   1Gi        RWO            slow           <unset>                 12m

NAME        READY   STATUS              RESTARTS   AGE
pod/nginx   0/1     ContainerCreating   0          13s
```

Let's confirm that the data really survives

```shell
$ kubectl exec nginx -n pv-ns -- sh -c 'echo "Hello from the PV" > /usr/share/nginx/html/index.html'

$ kubectl delete pod nginx -n pv-ns
pod "nginx" deleted from pv-ns namespace

$ kubectl apply -f pod.yaml
pod/nginx created

$ kubectl wait --for=condition=Ready pod/nginx -n pv-ns
pod/nginx condition met

$ kubectl exec nginx -n pv-ns -- cat /usr/share/nginx/html/index.html
Hello from the PV
```

```shell
$ kubectl api-resources --namespaced=false |grep -i volume
persistentvolumes                   pv           v1                                  false        PersistentVolume
volumeattachments                                storage.k8s.io/v1                   false        VolumeAttachment
volumeattributesclasses             vac          storage.k8s.io/v1                   false        VolumeAttributesClass
```

## Demonstrate Reclaim policy difference

```shell
$ kubectl get pod,pvc -n pv-ns
NAME        READY   STATUS    RESTARTS   AGE
pod/nginx   1/1     Running   0          30m

NAME                                    STATUS   VOLUME           CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
persistentvolumeclaim/my-hostpath-pvc   Bound    my-hostpath-pv   1Gi        RWO            slow           <unset>                 34m

$ kubectl delete pod nginx -n pv-ns
pod "nginx" deleted from pv-ns namespace

$ kubectl delete pvc my-hostpath-pvc -n pv-ns
persistentvolumeclaim "my-hostpath-pvc" deleted from pv-ns namespace

$ kubectl get pv
NAME             CAPACITY   ACCESS MODES   RECLAIM POLICY   STATUS     CLAIM                   STORAGECLASS   VOLUMEATTRIBUTESCLASS   REASON   AGE
my-hostpath-pv   1Gi        RWO            Retain           Released   pv-ns/my-hostpath-pvc   slow           <unset>                          21m

```

## Patching reclaim policy

```shell
$ kubectl patch pv/my-hostpath-pv -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
persistentvolume/my-hostpath-pv patched

$ kubectl get pv
No resources found
```

## StorageClass

```shell
$ kubectl get sc
NAME                 PROVISIONER                RECLAIMPOLICY   VOLUMEBINDINGMODE   ALLOWVOLUMEEXPANSION   AGE
standard (default)   k8s.io/minikube-hostpath   Delete          Immediate           false                  4d

$ kubectl get storageclasses standard  -o yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
...<removed for brevity>...
  name: standard
  resourceVersion: "290"
  uid: f41b765f-301f-4781-b9d0-46aec694336b
provisioner: k8s.io/minikube-hostpath
reclaimPolicy: Delete
volumeBindingMode: Immediate
```

## Dynamic Provisioning

```shell
$ kubectl create ns dynamicstorage
namespace/dynamicstorage created

$ kubectl get sc
NAME                 PROVISIONER                RECLAIMPOLICY   VOLUMEBINDINGMODE   ALLOWVOLUMEEXPANSION   AGE
standard (default)   k8s.io/minikube-hostpath   Delete          Immediate           false                  21d

$ kubectl apply -f pvc-dynamic.yaml -n dynamicstorage
persistentvolumeclaim/my-dynamic-hostpath-pvc created

$ kubectl get pod,pvc,pv -n dynamicstorage
NAME                                            STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
persistentvolumeclaim/my-dynamic-hostpath-pvc   Bound    pvc-54289397-483d-4729-a8f6-9b5df796c8c5   1Gi        RWO            standard       <unset>                 22m

NAME                                                        CAPACITY   ACCESS MODES   RECLAIM POLICY   STATUS   CLAIM                                    STORAGECLASS   VOLUMEATTRIBUTESCLASS   REASON   AGE
persistentvolume/pvc-54289397-483d-4729-a8f6-9b5df796c8c5   1Gi        RWO            Delete           Bound    dynamicstorage/my-dynamic-hostpath-pvc   standard       <unset>                          116s
```

> **Note:** If the PVC stays `Pending` on minikube, check that the provisioner is running with `kubectl get pod storage-provisioner -n kube-system`. If it is missing, restart the addon:
>
> minikube addons disable storage-provisioner
> minikube addons enable storage-provisioner

```shell
$ kubectl apply -f pod-with-dynamic-pvc.yaml -n dynamicstorage
pod/nginx-dynamic-storage created

$ kubectl get pod -n dynamicstorage
NAME                    READY   STATUS    RESTARTS   AGE
nginx-dynamic-storage   1/1     Running   0          5s
```

```shell
$ kubectl delete po nginx-dynamic-storage -n dynamicstorage
pod "nginx-dynamic-storage" deleted from dynamicstorage namespace

$ kubectl delete pvc my-dynamic-hostpath-pvc -n dynamicstorage
persistentvolumeclaim "my-dynamic-hostpath-pvc" deleted from dynamicstorage namespace

$ kubectl get pod,pvc,pv -n dynamicstorage
No resources found
```

## Real CSI Driver with minikube

> **Note:** Use a single-node minikube cluster for the CSI examples. The `csi-hostpath-driver` addon keeps each volume on one node, so cloning, snapshots, and expansion may fail on a cluster with several nodes. To keep your existing cluster, create a separate one with `minikube start -p storage-lab`, and add `-p storage-lab` to the `minikube addons` commands.


```shell
$ minikube addons enable volumesnapshots
...<removed for brevity>...
🌟  The 'volumesnapshots' addon is enabled

$ minikube addons enable csi-hostpath-driver
...<removed for brevity>...
🌟  The 'csi-hostpath-driver' addon is enabled
```

```shell
$ kubectl get sc
NAME                 PROVISIONER                RECLAIMPOLICY   VOLUMEBINDINGMODE   ALLOWVOLUMEEXPANSION   AGE
csi-hostpath-sc      hostpath.csi.k8s.io        Delete          Immediate           false                  10m
standard (default)   k8s.io/minikube-hostpath   Delete          Immediate           false                  4d1h
$ kubectl get csidrivers
NAME                  ATTACHREQUIRED   PODINFOONMOUNT   STORAGECAPACITY   TOKENREQUESTS   REQUIRESREPUBLISH   MODES                  AGE
hostpath.csi.k8s.io   false            true             true              <unset>         false               Persistent,Ephemeral   10m
$ kubectl get pods -n kube-system | grep csi
csi-hostpath-attacher-0                   1/1     Running   0              10m
csi-hostpath-resizer-0                    1/1     Running   0              10m
csi-hostpathplugin-c8llc                  6/6     Running   0              10m
````

Demo for CSI

```shell
$ kubectl apply -f csi-demo.yaml
persistentvolumeclaim/csi-pvc created
pod/csi-writer created

$ kubectl get pvc,pod -n dynamicstorage
NAME                            STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS      VOLUMEATTRIBUTESCLASS   AGE
persistentvolumeclaim/csi-pvc   Bound    pvc-c51b54fe-c978-4cfd-82fd-238c84476926   1Gi        RWO            csi-hostpath-sc   <unset>                 97s

NAME             READY   STATUS    RESTARTS   AGE
pod/csi-writer   1/1     Running   0          97s

$ kubectl exec csi-writer -n dynamicstorage -- cat /data/log.txt
Wed Dec 30 02:17:45 UTC 2026
```

```shell
$ kubectl apply -f pod-generic-ephemeral.yaml
pod/scratch-demo created

$ kubectl get pvc -n dynamicstorage
NAME                   STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS      VOLUMEATTRIBUTESCLASS   AGE
csi-pvc                Bound    pvc-c51b54fe-c978-4cfd-82fd-238c84476926   1Gi        RWO            csi-hostpath-sc   <unset>                 17m
scratch-demo-scratch   Bound    pvc-f87071b5-c5ba-41bf-8e10-1baf14ca4dca   1Gi        RWO            csi-hostpath-sc   <unset>                 5s

$ kubectl delete pod scratch-demo -n dynamicstorage
pod "scratch-demo" deleted from dynamicstorage namespace

$ kubectl get pvc -n dynamicstorage
NAME      STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS      VOLUMEATTRIBUTESCLASS   AGE
csi-pvc   Bound    pvc-c51b54fe-c978-4cfd-82fd-238c84476926   1Gi        RWO            csi-hostpath-sc   <unset>                 19m
```

## PVC Cloning

```shell
$ kubectl delete pod csi-writer -n dynamicstorage
pod "csi-writer" deleted from dynamicstorage namespace

$ kubectl apply -f pvc-cloning.yaml
persistentvolumeclaim/cloned-pvc created

$ kubectl get pvc -n dynamicstorage
NAME         STATUS    VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS      VOLUMEATTRIBUTESCLASS   AGE
cloned-pvc   Pending                                                                        csi-hostpath-sc   <unset>                 6s
csi-pvc      Bound     pvc-c51b54fe-c978-4cfd-82fd-238c84476926   1Gi        RWO            csi-hostpath-sc   <unset>                 25m
```

```shell
$ kubectl apply -f volume-snapshot.yaml
volumesnapshot.snapshot.storage.k8s.io/csi-pvc-snapshot created
$ kubectl get volumesnapshot -n dynamicstorage
NAME               READYTOUSE   SOURCEPVC   SOURCESNAPSHOTCONTENT   RESTORESIZE   SNAPSHOTCLASS            SNAPSHOTCONTENT                                    CREATIONTIME   AGE
csi-pvc-snapshot   true         csi-pvc                             1Gi           csi-hostpath-snapclass   snapcontent-6eb2ba4f-bbf7-4abe-a0a1-5664fa4cb2d0   5s             5s
$ kubectl apply -f pvc-from-snapshot.yaml
persistentvolumeclaim/restored-pvc created

$ kubectl get pvc -n dynamicstorage
NAME           STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS      VOLUMEATTRIBUTESCLASS   AGE
cloned-pvc     Bound    pvc-2bb04d64-32bd-4708-a6e8-6c34680dba72   1Gi        RWO            csi-hostpath-sc   <unset>                 5m20s
csi-pvc        Bound    pvc-c51b54fe-c978-4cfd-82fd-238c84476926   1Gi        RWO            csi-hostpath-sc   <unset>                 30m
restored-pvc   Bound    pvc-c5b97d68-b3f3-416e-8160-ff00cb553f63   1Gi        RWO            csi-hostpath-sc   <unset>                 77s
```

## Volume Expansion

```shell
$ kubectl patch sc csi-hostpath-sc -p '{"allowVolumeExpansion":true}'
storageclass.storage.k8s.io/csi-hostpath-sc patched

$ kubectl apply -f csi-demo.yaml
persistentvolumeclaim/csi-pvc unchanged
pod/csi-writer created

$ kubectl patch pvc csi-pvc -n dynamicstorage -p '{"spec":{"resources":{"requests":{"storage":"2Gi"}}}}'
persistentvolumeclaim/csi-pvc patched

$ kubectl get pvc csi-pvc -n dynamicstorage
NAME      STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS      VOLUMEATTRIBUTESCLASS   AGE
csi-pvc   Bound    pvc-c51b54fe-c978-4cfd-82fd-238c84476926   2Gi        RWO            csi-hostpath-sc   <unset>                 36m
```

```shell
$ kubectl get pvc -A -o custom-columns='NS:.metadata.namespace,NAME:.metadata.name,UNUSED:.status.conditions[?(@.type=="Unused")].status'
NS               NAME           UNUSED
dynamicstorage   cloned-pvc     True
dynamicstorage   csi-pvc        False
dynamicstorage   restored-pvc   True
```

## SELinux labels on shared volumes

```shell
$ kubectl delete ns dynamicstorage pv-ns
namespace "dynamicstorage" deleted
namespace "pv-ns" deleted
```
## Troubleshooting persistent storage

```shell
$ kubectl get pvc,pv -n <namespace>
$ kubectl describe pvc <pvc> -n <namespace>
$ kubectl describe pod <pod> -n <namespace>
$ kubectl get events -n <namespace> --sort-by=.lastTimestamp
$ kubectl get volumeattachments
$ kubectl get csidrivers,csinodes
```
