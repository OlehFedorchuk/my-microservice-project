variable "namespace" {
  description = "Namespace для Prometheus і Grafana"
  type        = string
  default     = "monitoring"
}

variable "release_name" {
  description = "Назва Helm-релізу (префікс сервісів: <release>-prometheus тощо)"
  type        = string
  default     = "monitoring"
}

variable "chart_version" {
  description = "Версія Helm-чарта kube-prometheus-stack"
  type        = string
  default     = "96.9.1"
}
