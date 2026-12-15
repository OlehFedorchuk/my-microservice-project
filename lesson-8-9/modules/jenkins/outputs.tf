output "jenkins_release_name" {
  value = helm_release.jenkins.name
}

output "jenkins_namespace" {
  value = helm_release.jenkins.namespace
}

output "jenkins_url" {
  description = "Зовнішня адреса Jenkins (LoadBalancer може з'явитись через 1-3 хв)"
  value = try(
    "http://${data.kubernetes_service_v1.jenkins.status[0].load_balancer[0].ingress[0].hostname}",
    "kubectl get svc jenkins -n ${helm_release.jenkins.namespace}"
  )
}

output "admin_password_command" {
  description = "Команда для отримання пароля admin"
  value       = "kubectl get secret jenkins -n ${helm_release.jenkins.namespace} -o jsonpath='{.data.jenkins-admin-password}' | base64 -d"
}

output "kaniko_role_arn" {
  value = aws_iam_role.jenkins_kaniko.arn
}
