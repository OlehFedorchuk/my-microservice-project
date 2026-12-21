# Helm + random (конфігурація провайдера helm — у кореневому main.tf)
terraform {
  required_providers {
    helm   = { source = "hashicorp/helm" }
    random = { source = "hashicorp/random" }
  }
}
