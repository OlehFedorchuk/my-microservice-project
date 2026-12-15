# Kubernetes + Helm (конфігурація провайдерів — у кореневому main.tf)
terraform {
  required_providers {
    kubernetes = {
      source = "hashicorp/kubernetes"
    }
    helm = {
      source = "hashicorp/helm"
    }
  }
}
