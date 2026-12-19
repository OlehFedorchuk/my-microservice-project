variable "namespace" {
  type    = string
  default = "jenkins"
}

variable "chart_version" {
  description = "Версія Helm-чарта jenkins (https://charts.jenkins.io)"
  type        = string
  default     = "5.7.15"
}

variable "service_account_name" {
  description = "Service Account для Jenkins та агентів (IRSA -> ECR push)"
  type        = string
  default     = "jenkins-sa"
}

variable "cluster_name" {
  type = string
}

variable "oidc_provider_arn" {
  type = string
}

variable "oidc_provider_url" {
  description = "OIDC issuer без https://"
  type        = string
}

variable "ecr_repository_arn" {
  type = string
}

variable "ecr_repository_url" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "github_username" {
  type = string
}

variable "github_token" {
  type      = string
  sensitive = true
}

variable "app_repo_url" {
  description = "Репозиторій з Django-кодом та Jenkinsfile"
  type        = string
}

variable "charts_repo_url" {
  description = "Репозиторій з Helm-чартом, у якому Jenkins оновлює тег"
  type        = string
}

variable "app_context_dir" {
  description = "Тека з Dockerfile (контекст збірки Kaniko)"
  type        = string
  default     = "."
}

variable "jenkinsfile_path" {
  description = "Шлях до Jenkinsfile у репозиторії застосунку"
  type        = string
  default     = "Jenkinsfile"
}

variable "chart_values_path" {
  description = "Шлях до values.yaml чарта, у якому Jenkins оновлює тег"
  type        = string
  default     = "charts/django-app/values.yaml"
}
