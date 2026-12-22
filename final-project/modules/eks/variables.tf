variable "cluster_name" { type = string }
variable "kubernetes_version" { type = string }
variable "subnet_ids" { type = list(string) }
variable "node_instance_types" { type = list(string) }
variable "node_desired_size" { type = number }
variable "node_min_size" { type = number }
variable "node_max_size" { type = number }

variable "public_access_cidrs" {
  description = "CIDR-блоки, з яких дозволено доступ до публічного endpoint Kubernetes API"
  type        = list(string)
}
