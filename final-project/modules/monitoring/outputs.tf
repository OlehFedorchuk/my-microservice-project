output "namespace" {
  value = helm_release.kube_prometheus_stack.namespace
}

output "grafana_url" {
  description = "Grafana не відкрита в інтернет: адреса працює, поки запущено port-forward"
  value       = "http://localhost:3000"
}

output "grafana_port_forward_command" {
  value = "kubectl -n ${var.namespace} port-forward svc/grafana 3000:80"
}

output "grafana_admin_password_command" {
  description = "Пароль користувача admin у Grafana"
  value       = "kubectl -n ${var.namespace} get secret grafana -o jsonpath='{.data.admin-password}' | base64 -d"
}

output "prometheus_port_forward_command" {
  value = "kubectl -n ${var.namespace} port-forward svc/${var.release_name}-prometheus 9090:9090"
}
