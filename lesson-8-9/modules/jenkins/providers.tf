# Оголошення провайдерів модуля.
# Самі провайдери (з підключенням до EKS) конфігуруються в кореневому main.tf
# і передаються в модуль автоматично.
terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    kubernetes = {
      source = "hashicorp/kubernetes"
    }
    helm = {
      source = "hashicorp/helm"
    }
  }
}
