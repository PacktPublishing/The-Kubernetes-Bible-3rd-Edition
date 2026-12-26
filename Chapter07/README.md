# Exposing Your Pods with Services

## Creat a Kubernetes Cluster

```shell
$ minikube start \
  --driver=kvm2 \
  --nodes=3 \
  --kubernetes-version=v1.37.0 \
  --cni=calico \
  --memory=3072 \
  --cpus=3
```

## Working samples

```shell
$ kubectl apply -f new-nginx-pod.yaml
pod/new-nginx-pod created

$ kubectl get po -o wide
NAME            READY   STATUS    RESTARTS   AGE    IP               NODE           NOMINATED NODE   READINESS GATES
new-nginx-pod   1/1     Running   0          2m1s   10.244.205.194   minikube-m02   <none>           <none>

$ kubectl delete -f new-nginx-pod.yaml
pod "new-nginx-pod" deleted from default namespace

$ kubectl apply -f new-nginx-pod.yaml
pod/new-nginx-pod created

$ kubectl wait --for=condition=Ready pod/new-nginx-pod --timeout=120s
pod/new-nginx-pod condition met

$ kubectl get po -o wide
NAME            READY   STATUS    RESTARTS   AGE   IP             NODE       NOMINATED NODE   READINESS GATES
new-nginx-pod   1/1     Running   0          97s   10.244.0.110   minikube   <none>           <none>
```

## service-traffic-distribution

```shell
$ kubectl apply -f service-traffic-distribution.yaml
service/webapp-same-zone created

$ kubectl get service webapp-same-zone -o jsonpath='{.spec.trafficDistribution}{"\n"}'
PreferSameZone

$ kubectl delete -f service-traffic-distribution.yaml
service "webapp-same-zone" deleted from default namespace
```

## Creating services

```shell
$ kubectl run nginx --image nginx --expose=true --port=80
service/nginx created
pod/nginx created

$ kubectl wait --for=condition=Ready pod/nginx --timeout=120s
pod/nginx condition met

$ kubectl get po,svc nginx
NAME        READY   STATUS    RESTARTS   AGE
pod/nginx   1/1     Running   0          41s

NAME            TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)   AGE
service/nginx   ClusterIP   10.108.249.118   <none>        80/TCP    41s

$ kubectl get po nginx --show-labels
NAME    READY   STATUS    RESTARTS   AGE   LABELS
nginx   1/1     Running   0          47s   run=nginx

$ kubectl describe svc nginx
Name:                     nginx
Namespace:                default
Labels:                   <none>
Annotations:              <none>
Selector:                 run=nginx
Type:                     ClusterIP
IP Family Policy:         SingleStack
IP Families:              IPv4
IP:                       10.108.249.118
IPs:                      10.108.249.118
Port:                     <unset>  80/TCP
TargetPort:               80/TCP
Endpoints:                10.244.205.196:80
Session Affinity:         None
Internal Traffic Policy:  Cluster
Events:                   <none>
```

```shell
# temp Port-forward to see the nginx app
$ kubectl port-forward service/nginx 8080:80
Forwarding from 127.0.0.1:8080 -> 80
Forwarding from [::1]:8080 -> 80
Handling connection for 8080

# Open another console and check the URL as follows
$ curl 127.0.0.1:8080
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
...<removed for brevity>...
```

## Checking endpointslices

```shell
$ kubectl get endpointslices -l kubernetes.io/service-name=nginx
NAME          ADDRESSTYPE   PORTS   ENDPOINTS        AGE
nginx-4gkvn   IPv4          80      10.244.205.196   8m6s
```

```shell
# if you want to test it with NodePort in minikube
$ kubectl expose pod nginx --port=80 --type=NodePort
service/nginx exposed

$ minikube service --url nginx
http://192.168.49.2:32156

$ curl http://192.168.49.2:32156
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
<style>
html { color-scheme: light dark; }
body { width: 35em; margin: 0 auto;
font-family: Tahoma, Verdana, Arial, sans-serif; }
</style>
</head>
<body>
<h1>Welcome to nginx!</h1>
<p>If you see this page, the nginx web server is successfully installed and
working. Further configuration is required.</p>

<p>For online documentation and support please refer to
<a href="http://nginx.org/">nginx.org</a>.<br/>
Commercial support is available at
<a href="http://nginx.com/">nginx.com</a>.</p>

<p><em>Thank you for using nginx.</em></p>
</body>
</html>
```

## Utility Pod - k8sutils

```shell
$ kubectl apply -f k8sutils.yaml
pod/k8sutils created

$ kubectl get po k8sutils
NAME       READY   STATUS    RESTARTS   AGE
k8sutils   1/1     Running   0          2m
```

```shell
$ kubectl exec -it k8sutils -- nslookup nginx.default.svc.cluster.local
...<removed for brevity>...
Server:         10.96.0.10
Address:        10.96.0.10#53

Name:   nginx.default.svc.cluster.local
Address: 10.108.249.118
;; Got recursion not available from 10.96.0.10
```

```shell
$ kubectl exec -it k8sutils -- curl nginx.default.svc.cluster.local
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
...<removed for brevity>...
```

## NodePort Service

```shell
$ kubectl run whoami1 --image=traefik/whoami --port 80 --labels="app=whoami"
pod/whoami1 created

$ kubectl run whoami2 --image=traefik/whoami --port 80 --labels="app=whoami"
pod/whoami2 created

$ kubectl get pods -l app=whoami --show-labels
NAME      READY   STATUS    RESTARTS   AGE   LABELS
whoami1   1/1     Running   0          84s   app=whoami
whoami2   1/1     Running   0          76s   app=whoami
```

```shell
$ kubectl apply -f nodeport-whoami.yaml
service/nodeport-whoami created

$ kubectl get service nodeport-whoami
NAME              TYPE       CLUSTER-IP     EXTERNAL-IP   PORT(S)        AGE
nodeport-whoami   NodePort   10.105.82.75   <none>        80:30001/TCP   5s
```

```shell
$ minikube ip
192.168.39.162

$ minikube service --url nodeport-whoami
http://192.168.39.162:30001

# Call the Service several
$ for i in 1 2 3 4 5 6; do curl -s http://$(minikube ip):30001 | grep Hostname; done
Hostname: whoami1
Hostname: whoami2
Hostname: whoami1
Hostname: whoami2
Hostname: whoami1
Hostname: whoami1

$ kubectl get service
NAME              TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)        AGE
example-service   ClusterIP   10.106.224.122   <none>        80/TCP         26d
kubernetes        ClusterIP   10.96.0.1        <none>        443/TCP        26d
nodeport-whoami   NodePort    10.100.85.171    <none>        80:30001/TCP   21s

$ kubectl describe service nodeport-whoami
Name:                     nodeport-whoami
Namespace:                default
Labels:                   <none>
Annotations:              <none>
Selector:                 app=whoami
Type:                     NodePort
IP Family Policy:         SingleStack
IP Families:              IPv4
IP:                       10.105.82.75
IPs:                      10.105.82.75
Port:                     <unset>  80/TCP
TargetPort:               80/TCP
NodePort:                 <unset>  30001/TCP
Endpoints:                10.244.151.3:80,10.244.205.198:80
Session Affinity:         None
External Traffic Policy:  Cluster
Internal Traffic Policy:  Cluster
Events:                   <none>

$ kubectl get pods -l app=whoami -o wide
NAME      READY   STATUS    RESTARTS   AGE   IP               NODE           NOMINATED NODE   READINESS GATES
whoami1   1/1     Running   0          14m   10.244.205.198   minikube-m02   <none>           <none>
whoami2   1/1     Running   0          14m   10.244.151.3     minikube-m03   <none>           <none>
```

```shell
$ kubectl delete svc/nodeport-whoami
service "nodeport-whoami" deleted from default namespace
```

## ClusterIP

```shell
$ kubectl run nginx-clusterip --image=nginx:1.30 --expose=true --port=80
service/nginx-clusterip created
pod/nginx-clusterip created

$ kubectl describe svc/nginx-clusterip
Name:                     nginx-clusterip
Namespace:                default
Labels:                   <none>
Annotations:              <none>
Selector:                 run=nginx-clusterip
Type:                     ClusterIP
IP Family Policy:         SingleStack
IP Families:              IPv4
IP:                       10.108.136.240
IPs:                      10.108.136.240
Port:                     <unset>  80/TCP
TargetPort:               80/TCP
Endpoints:                10.244.205.199:80
Session Affinity:         None
Internal Traffic Policy:  Cluster
Events:                   <none>

$ kubectl get pods/nginx-clusterip --show-labels
NAME              READY   STATUS    RESTARTS   AGE   LABELS
nginx-clusterip   1/1     Running   0          30s   run=nginx-clusterip

$ kubectl exec k8sutils -- curl -s nginx-clusterip.default.svc.cluster.local
<!DOCTYPE html>
...<removed for brevity>...
<title>Welcome to nginx!</title>
<style>
...<removed for brevity>...
<h1>Welcome to nginx!</h1>
<p>If you see this page, nginx is successfully installed and working.
Further configuration is required for the web server, reverse proxy,
API gateway, load balancer, content cache, or other features.</p>
...<removed for brevity>...
```

Delete ClusterIP

```shell
$ kubectl delete svc nginx-clusterip
service "nginx-clusterip" deleted from default namespace
```

Declarative way

```shell
$ kubectl apply -f clusterip-service.yaml
service/nginx-clusterip created

$ kubectl get svc nginx-clusterip
NAME              TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE
nginx-clusterip   ClusterIP   10.98.205.86   <none>        80/TCP    118s
```

### appProtocol

```shell
  ports:
    - name: grpc
      port: 50051
      targetPort: 50051
      protocol: TCP
      appProtocol: kubernetes.io/h2c
```

Delete ClusterIP

```shell
$ kubectl delete svc nginx-clusterip
service "nginx-clusterip" deleted from default namespace
```

## ClusterIP Headless

```shell
$ kubectl apply -f clusterip-headless.yaml
service/nginx-clusterip-headless created

$ kubectl get svc nginx-clusterip-headless
NAME                       TYPE        CLUSTER-IP   EXTERNAL-IP   PORT(S)   AGE
nginx-clusterip-headless   ClusterIP   None         <none>        80/TCP    51s
$ kubectl exec k8sutils -- nslookup nginx-clusterip-headless.default.svc.cluster.local

$ kubectl exec k8sutils -- nslookup nginx-clusterip-headless.default.svc.cluster.local
...<removed for brevity>...
Server:         10.96.0.10
Address:        10.96.0.10#53

Name:   nginx-clusterip-headless.default.svc.cluster.local
Address: 10.244.205.199

$ kubectl get pod nginx-clusterip -o jsonpath='{.status.podIP}{"\n"}'
10.244.205.199
```

## LoadBalancer Type

```shell
$ kubectl apply -f loadbalancer-mixed-protocol.yaml
service/dns-external created

$ kubectl get svc dns-external
NAME           TYPE           CLUSTER-IP     EXTERNAL-IP   PORT(S)                     AGE
dns-external   LoadBalancer   10.99.32.103   <pending>     53:31241/UDP,53:31241/TCP   3s
```

```shell
$ kubectl delete svc dns-external
service "dns-external" deleted from default namespace
```

### LoadBalancer Services on a local cluster

```shell
$ kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.16.2/config/manifests/metallb-native.yaml

$ kubectl wait -n metallb-system --for=condition=Available deployment/controller --timeout=120s

$ kubectl rollout status -n metallb-system daemonset/speaker --timeout=120s
daemon set "speaker" successfully rolled out
```

```shell
$ kubectl apply -f metallb-pool.yaml
ipaddresspool.metallb.io/lab-pool created
l2advertisement.metallb.io/lab-l2 created

$ kubectl apply -f loadbalancer-whoami.yaml
service/loadbalancer-whoami created

$ kubectl get service loadbalancer-whoami
NAME                  TYPE           CLUSTER-IP      EXTERNAL-IP      PORT(S)        AGE
loadbalancer-whoami   LoadBalancer   10.108.22.121   192.168.39.240   80:32112/TCP   2m7s

$ curl -s http://192.168.39.240 | grep Hostname
Hostname: whoami2
```

## Implementing ReadinessProbe

```shell
$ kubectl apply -f nginx-pod-with-readiness-http.yaml
pod/nginx-pod-with-readiness-http created

$ kubectl get pod nginx-pod-with-readiness-http
NAME                            READY   STATUS    RESTARTS   AGE
nginx-pod-with-readiness-http   0/1     Running   0          2s

$ sleep 20

$ kubectl get pod nginx-pod-with-readiness-http
NAME                            READY   STATUS    RESTARTS   AGE
nginx-pod-with-readiness-http   1/1     Running   0          70s
```


## Named port

```yaml
ports:
- name: liveness-port
  containerPort: 8080
  hostPort: 8080

livenessProbe:
  httpGet:
    path: /healthz
    port: liveness-port
```

## Troubleshooting Services

```shell
$ kubectl get endpointslices -l kubernetes.io/service-name=loadbalancer-whoami
$ kubectl get pods --show-labels
$ kubectl describe service loadbalancer-whoami
$ kubectl exec -it k8sutils -- nslookup loadbalancer-whoami.default
$ kubectl exec -it k8sutils -- curl -v --max-time 3 loadbalancer-whoami.default:80
```

## Appendix

### Building container image - k8sutils

```shell
$ podman build --platform linux/amd64,linux/arm64 --manifest k8sutils:debian13 .

$ podman run --rm localhost/k8sutils:debian13 nslookup -version
nslookup 9.20.30-1~deb13u1-Debian

$ podman run --rm localhost/k8sutils:debian13 curl --version
curl 8.14.1 (x86_64-pc-linux-gnu) libcurl/8.14.1 OpenSSL/3.5.10 zlib/1.3.1 brotli/1.1.0 zstd/1.5.7 libidn2/2.3.8 libpsl/0.21.2 libssh2/1.11.1 nghttp2/1.64.0 nghttp3/1.8.0 librtmp/2.3 OpenLDAP/2.6.10
Release-Date: 2025-06-04, security patched: 8.14.1-2+deb13u7
Protocols: dict file ftp ftps gopher gophers http https imap imaps ipfs ipns ldap ldaps mqtt pop3 pop3s rtmp rtsp scp sftp smb smbs smtp smtps telnet tftp ws wss
Features: alt-svc AsynchDNS brotli GSS-API HSTS HTTP2 HTTP3 HTTPS-proxy IDN IPv6 Kerberos Largefile libz NTLM PSL SPNEGO SSL threadsafe TLS-SRP UnixSockets zstd

$ podman login quay.io

$ podman manifest push --all localhost/k8sutils:debian13 docker://quay.io/iamgini/k8sutils:debian13
```
