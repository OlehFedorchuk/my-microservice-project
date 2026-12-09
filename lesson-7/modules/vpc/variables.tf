variable "vpc_cidr_block" {
  description = "CIDR-блок VPC"
  type        = string
}

variable "public_subnets" {
  description = "CIDR-блоки публічних підмереж"
  type        = list(string)
}

variable "private_subnets" {
  description = "CIDR-блоки приватних підмереж"
  type        = list(string)
}

variable "availability_zones" {
  description = "Зони доступності для підмереж"
  type        = list(string)
}

variable "vpc_name" {
  description = "Назва VPC для тегів ресурсів"
  type        = string
}

variable "eks_cluster_name" {
  description = "Назва EKS-кластера для тегів підмереж (порожньо, якщо EKS не використовується)"
  type        = string
  default     = ""
}