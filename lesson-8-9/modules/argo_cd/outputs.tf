output "argocd_namespace" {
  value = helm_release.argo_cd.namespace
}

output "argocd_server" {
  description = "Адреса UI Argo CD (LoadBalancer може з'явитись через 1-3 хв)"
  value = try(
    "http://${data.kubernetes_service_v1.argocd_server.status[0].load_balancer[0].ingress[0].hostname}",
    "kubectl get svc ${var.name}-server -n ${var.namespace}"
  )
}

output "admin_password_command" {
  description = "Початковий пароль користувача admin"
  value       = "kubectl -n ${var.namespace} get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
}
