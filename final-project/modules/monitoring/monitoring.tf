# kube-prometheus-stack: Prometheus Operator, Prometheus, Grafana з готовими
# дашбордами, node-exporter і kube-state-metrics.
# Сервіси ClusterIP: доступ лише через kubectl port-forward.

resource "random_password" "grafana_admin" {
  length  = 20
  special = false
}

resource "helm_release" "kube_prometheus_stack" {
  name             = var.release_name
  namespace        = var.namespace
  create_namespace = true
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = var.chart_version
  timeout          = 900

  # Не чекати, поки Helm видалить усі об'єкти: при uninstall оператор зникає
  # раніше за Prometheus, і його finalizer блокує видалення до таймауту.
  # Залишки зникають разом із кластером EKS.
  wait = false

  values = [file("${path.module}/values.yaml")]

  set_sensitive = [
    {
      name  = "grafana.adminPassword"
      value = random_password.grafana_admin.result
    }
  ]
}
