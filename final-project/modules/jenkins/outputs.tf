output "jenkins_release_name" {
  value = helm_release.jenkins.name
}

output "jenkins_namespace" {
  value = helm_release.jenkins.namespace
}

output "jenkins_url" {
  description = "Jenkins не відкритий в інтернет: адреса працює, поки запущено port-forward"
  value       = "http://localhost:8080"
}

output "port_forward_command" {
  value = "kubectl -n ${helm_release.jenkins.namespace} port-forward svc/jenkins 8080:8080"
}

output "admin_password_command" {
  description = "Команда для отримання пароля admin"
  value       = "kubectl get secret jenkins -n ${helm_release.jenkins.namespace} -o jsonpath='{.data.jenkins-admin-password}' | base64 -d"
}

output "kaniko_role_arn" {
  value = aws_iam_role.jenkins_kaniko.arn
}
