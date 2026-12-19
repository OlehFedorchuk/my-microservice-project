variable "name" {
  description = "Назва Helm release Argo CD"
  type        = string
  default     = "argocd"
}

variable "namespace" {
  description = "Namespace для Argo CD"
  type        = string
  default     = "argocd"
}

variable "chart_version" {
  description = "Версія Helm-чарта argo-cd (https://argoproj.github.io/argo-helm)"
  type        = string
  default     = "7.7.11"
}

variable "charts_repo_url" {
  description = "Git-репозиторій з charts/django-app"
  type        = string
}

variable "chart_path" {
  description = "Шлях до Helm-чарта в репозиторії"
  type        = string
  default     = "charts/django-app"
}

variable "app_name" {
  description = "Назва Argo CD Application (вона ж — назва Helm release: Deployment, Service, <name>-config)"
  type        = string
  default     = "django"
}

variable "target_revision" {
  description = "Гілка, за якою стежить Argo CD"
  type        = string
  default     = "main"
}

variable "app_namespace" {
  description = "Namespace, у який деплоїться django-app"
  type        = string
  default     = "django"
}

variable "github_username" {
  type = string
}

variable "github_token" {
  type      = string
  sensitive = true
}
