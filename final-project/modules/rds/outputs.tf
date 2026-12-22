# Однакові виводи для обох режимів: код, що використовує модуль,
# не мусить знати, Aurora це чи звичайна RDS.

output "is_aurora" {
  description = "true, якщо створено Aurora-кластер"
  value       = var.use_aurora
}

output "endpoint" {
  description = "Адреса (host) для підключення застосунку. Aurora: endpoint writer-а"
  value       = var.use_aurora ? one(aws_rds_cluster.this[*].endpoint) : one(aws_db_instance.this[*].address)
}

output "reader_endpoint" {
  description = "Лише Aurora: endpoint для читання (розподіляє запити між reader-ами). Для RDS — null"
  value       = one(aws_rds_cluster.this[*].reader_endpoint)
}

output "port" {
  description = "Порт БД"
  value       = local.port
}

output "db_name" {
  description = "Назва бази даних"
  value       = var.db_name
}

output "username" {
  description = "Ім'я адміністратора"
  value       = var.username
}

output "master_user_secret_arn" {
  description = "ARN секрету в Secrets Manager з паролем (якщо пароль генерує AWS)"
  value       = var.use_aurora ? one(flatten(aws_rds_cluster.this[*].master_user_secret[*].secret_arn)) : one(flatten(aws_db_instance.this[*].master_user_secret[*].secret_arn))
}

output "engine" {
  description = "Фактичний рушій (postgres, mysql, aurora-postgresql, aurora-mysql)"
  value       = local.engine
}

output "engine_version" {
  description = "Фактична версія рушія"
  value       = var.use_aurora ? one(aws_rds_cluster.this[*].engine_version_actual) : one(aws_db_instance.this[*].engine_version_actual)
}

output "instance_class" {
  description = "Клас інстансу"
  value       = local.instance_class
}

output "security_group_id" {
  description = "Security Group бази (щоб дозволити до неї доступ з інших ресурсів)"
  value       = aws_security_group.this.id
}

output "subnet_group_name" {
  description = "Назва DB Subnet Group"
  value       = aws_db_subnet_group.this.name
}

output "parameter_group_name" {
  description = "Назва parameter group з базовими параметрами"
  value       = aws_db_parameter_group.this.name
}

output "cluster_parameter_group_name" {
  description = "Лише Aurora: назва cluster parameter group. Для RDS — null"
  value       = one(aws_rds_cluster_parameter_group.this[*].name)
}
