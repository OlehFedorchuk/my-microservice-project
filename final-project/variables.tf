# Усе, що не є секретом і не залежить від GitHub, лежить у locals (main.tf).

variable "github_username" {
  description = "GitHub-користувач: Jenkins клонує й пушить, Argo CD читає репозиторій"
  type        = string
}

variable "github_token" {
  description = "GitHub Personal Access Token зі scope repo"
  type        = string
  sensitive   = true
}

variable "app_repo_url" {
  description = "HTTPS URL репозиторію з кодом Django і Jenkinsfile"
  type        = string
}

variable "charts_repo_url" {
  description = "HTTPS URL окремого репозиторію з Helm-чартом (за ним стежить Argo CD, у нього Jenkins пушить новий тег)"
  type        = string
}

variable "app_context_dir" {
  description = "Тека з Dockerfile у репозиторії застосунку (контекст збірки Kaniko)"
  type        = string
  default     = "final-project/Django"
}

variable "jenkinsfile_path" {
  description = "Шлях до Jenkinsfile у репозиторії застосунку"
  type        = string
  default     = "final-project/Django/Jenkinsfile"
}

variable "chart_path" {
  description = "Шлях до Helm-чарта в репозиторії з чартом"
  type        = string
  default     = "charts/django-app"
}

variable "use_aurora" {
  description = "Тип бази в модулі rds: false — звичайна RDS (Free Tier), true — Aurora-кластер"
  type        = bool
  default     = false
}

variable "cluster_public_access_cidrs" {
  description = "Адреси, з яких дозволено доступ до Kubernetes API (ваша IP у форматі x.x.x.x/32)"
  type        = list(string)

  validation {
    condition     = length(var.cluster_public_access_cidrs) > 0 && !contains(var.cluster_public_access_cidrs, "0.0.0.0/0")
    error_message = "Вкажіть конкретні адреси (наприклад \"203.0.113.10/32\"), а не 0.0.0.0/0."
  }
}
