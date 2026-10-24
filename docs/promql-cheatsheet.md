# PromQL Cheatsheet

Paste these into Prometheus (Graph tab) or a Grafana panel.

```promql
# CPU usage %
100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)

# Memory usage %
(1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes) * 100

# Disk usage % per mount
(1 - node_filesystem_avail_bytes{fstype!~"tmpfs|overlay"} / node_filesystem_size_bytes{fstype!~"tmpfs|overlay"}) * 100

# Network received (bytes/sec)
rate(node_network_receive_bytes_total{device!="lo"}[5m])

# 1-minute load average
node_load1

# Which targets are down
up == 0
```

## Kubernetes (with kube-prometheus-stack)

```promql
# Pods not running, per namespace
sum by (namespace) (kube_pod_status_phase{phase!~"Running|Succeeded"})

# Container restarts in the last hour
increase(kube_pod_container_status_restarts_total[1h]) > 0

# CPU used per namespace (cores)
sum by (namespace) (rate(container_cpu_usage_seconds_total{container!=""}[5m]))

# Memory used per namespace
sum by (namespace) (container_memory_working_set_bytes{container!=""})

# Deployments with unavailable replicas
kube_deployment_status_replicas_unavailable > 0
```
