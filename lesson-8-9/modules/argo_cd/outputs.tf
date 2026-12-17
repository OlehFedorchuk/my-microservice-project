output "argocd_namespace" {
  value = helm_release.argo_cd.namespace
}

output "argocd_server" {
  description = "Argo CD не відкритий в інтернет: адреса працює, поки запущено port-forward"
  value       = "http://localhost:8081"
}

output "port_forward_command" {
  value = "kubectl -n ${var.namespace} port-forward svc/${var.name}-server 8081:80"
}

output "admin_password_command" {
  description = "Початковий пароль користувача admin"
  value       = "kubectl -n ${var.namespace} get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
}
