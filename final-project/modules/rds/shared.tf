# Спільні ресурси для обох режимів (RDS і Aurora):
# DB Subnet Group, Security Group і parameter group з базовими параметрами.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

locals {
  is_postgres = var.engine == "postgres"

  # Для Aurora рушій називається aurora-postgresql / aurora-mysql
  engine = var.use_aurora ? (local.is_postgres ? "aurora-postgresql" : "aurora-mysql") : var.engine

  port = coalesce(var.port, local.is_postgres ? 5432 : 3306)

  # Сімейство parameter group: postgres17, aurora-postgresql17, mysql8.4, aurora-mysql8.0 …
  # PostgreSQL — лише мажорна версія, MySQL — major.minor
  version_parts          = split(".", var.engine_version)
  family_version         = local.is_postgres ? local.version_parts[0] : join(".", slice(local.version_parts, 0, 2))
  parameter_group_family = coalesce(var.parameter_group_family, "${local.engine}${local.family_version}")

  # db.t3.micro входить у Free Tier, але Aurora його не підтримує
  instance_class = coalesce(var.instance_class, var.use_aurora ? "db.t4g.medium" : "db.t3.micro")

  # Без пароля в змінних AWS сам генерує його і зберігає в Secrets Manager
  manage_master_password = var.password == null

  # Базові параметри. log_statement і work_mem є лише в PostgreSQL,
  # тому для MySQL використовуються найближчі аналоги.
  # tomap(): обидві гілки мають однаковий тип map(object), хоча ключі різні
  base_parameters = local.is_postgres ? tomap({
    max_connections = { value = tostring(var.max_connections), apply_method = "pending-reboot" } # статичний параметр
    log_statement   = { value = var.log_statement, apply_method = "immediate" }
    work_mem        = { value = tostring(var.work_mem), apply_method = "immediate" } # КБ
    }) : tomap({
    max_connections  = { value = tostring(var.max_connections), apply_method = "immediate" }
    general_log      = { value = var.log_statement == "all" ? "1" : "0", apply_method = "immediate" }
    sort_buffer_size = { value = tostring(var.work_mem * 1024), apply_method = "immediate" } # байти
  })

  extra_parameters = { for k, v in var.extra_parameters : k => { value = v, apply_method = "pending-reboot" } }
  parameters       = merge(local.base_parameters, local.extra_parameters)

  tags = merge({ Name = var.name, ManagedBy = "terraform" }, var.tags)
}

# ---------------------------------------------------------------------------
# DB Subnet Group: у яких підмережах (зонах) може працювати база
# ---------------------------------------------------------------------------
resource "aws_db_subnet_group" "this" {
  name        = "${var.name}-subnets"
  description = "Subnets for ${var.name}"
  subnet_ids  = var.subnet_ids
  tags        = local.tags
}

# ---------------------------------------------------------------------------
# Security Group: підключення лише на порт БД і лише з дозволених джерел
# ---------------------------------------------------------------------------
resource "aws_security_group" "this" {
  name        = "${var.name}-db"
  description = "Access to ${var.name} (${var.engine}) on port ${local.port}"
  vpc_id      = var.vpc_id
  tags        = local.tags
}

resource "aws_vpc_security_group_ingress_rule" "cidr" {
  count = length(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "DB access from ${var.allowed_cidr_blocks[count.index]}"
  ip_protocol       = "tcp"
  from_port         = local.port
  to_port           = local.port
  cidr_ipv4         = var.allowed_cidr_blocks[count.index]
}

resource "aws_vpc_security_group_ingress_rule" "security_group" {
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "DB access from security group"
  ip_protocol                  = "tcp"
  from_port                    = local.port
  to_port                      = local.port
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.this.id
  description       = "Outbound traffic"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# ---------------------------------------------------------------------------
# Parameter group з базовими параметрами (max_connections, log_statement, work_mem).
# RDS: підключається до aws_db_instance; Aurora: до інстансів кластера.
# ---------------------------------------------------------------------------
resource "aws_db_parameter_group" "this" {
  # name_prefix: AWS додає унікальний суфікс, тож create_before_destroy не
  # конфліктує зі старою групою при зміні engine/версії або RDS <-> Aurora.
  name_prefix = "${var.name}-${replace(local.parameter_group_family, ".", "-")}-"
  family      = local.parameter_group_family
  description = "Base parameters for ${var.name} (${local.parameter_group_family})"

  dynamic "parameter" {
    for_each = local.parameters
    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  tags = local.tags

  # Нова група створюється до видалення старої (напр. при зміні версії БД)
  lifecycle {
    create_before_destroy = true
  }
}
