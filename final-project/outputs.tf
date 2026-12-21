output "ecr_repository_url" { value = module.ecr.repository_url }
output "cluster_name" { value = module.eks.cluster_name }
output "cluster_endpoint" { value = module.eks.cluster_endpoint }
output "configure_kubectl" { value = "aws eks update-kubeconfig --region ${local.aws_region} --name ${module.eks.cluster_name}" }
output "vpc_id" { value = module.vpc.vpc_id }
output "private_subnet_ids" { value = module.vpc.private_subnet_ids }
output "public_subnet_ids" { value = module.vpc.public_subnet_ids }
output "s3_state_bucket" { value = module.s3_backend.s3_bucket_name }
output "dynamodb_lock_table" { value = module.s3_backend.dynamodb_table_name }
output "nat_gateway_id" { value = module.vpc.nat_gateway_id }

# Jenkins
output "jenkins_url" { value = module.jenkins.jenkins_url }
output "jenkins_port_forward_command" { value = module.jenkins.port_forward_command }
output "jenkins_admin_password_command" { value = module.jenkins.admin_password_command }

# Argo CD
output "argocd_url" { value = module.argo_cd.argocd_server }
output "argocd_port_forward_command" { value = module.argo_cd.port_forward_command }
output "argocd_admin_password_command" { value = module.argo_cd.admin_password_command }

# База даних (модуль rds)
output "rds_is_aurora" { value = module.rds.is_aurora }
output "rds_endpoint" { value = module.rds.endpoint }
output "rds_port" { value = module.rds.port }
output "rds_engine" { value = "${module.rds.engine} ${module.rds.engine_version}" }
output "rds_instance_class" { value = module.rds.instance_class }
output "rds_parameter_group_name" { value = module.rds.parameter_group_name }
output "django_db_password_command" {
  value = "kubectl -n django get secret django-secrets -o jsonpath='{.data.POSTGRES_PASSWORD}' | base64 -d"
}

# Моніторинг
output "grafana_url" { value = module.monitoring.grafana_url }
output "grafana_port_forward_command" { value = module.monitoring.grafana_port_forward_command }
output "grafana_admin_password_command" { value = module.monitoring.grafana_admin_password_command }
output "prometheus_port_forward_command" { value = module.monitoring.prometheus_port_forward_command }
