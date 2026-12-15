variable "vpc_cidr_block" {
  description = "CIDR-блок для VPC"
  type        = string
}

variable "public_subnets" {
  description = "Список CIDR-блоків для публічних підмереж"
  type        = list(string)
}

variable "private_subnets" {
  description = "Список CIDR-блоків для приватних підмереж"
  type        = list(string)
}

variable "availability_zones" {
  description = "Список зон доступності (по одній на кожну пару підмереж)"
  type        = list(string)
}

variable "vpc_name" {
  description = "Ім'я VPC (використовується як префікс у тегах)"
  type        = string
}
