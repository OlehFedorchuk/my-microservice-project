# ---------------------------------------------------------------------------
# Основне: що створювати
# ---------------------------------------------------------------------------
variable "name" {
  description = "Назва бази: префікс для всіх ресурсів (ідентифікатор інстансу/кластера, subnet group, security group, parameter group)"
  type        = string
  default     = "app-db"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,40}$", var.name))
    error_message = "name: малі латинські літери, цифри й дефіс, починається з літери, до 41 символу."
  }
}

variable "use_aurora" {
  description = "true — Aurora Cluster з writer-інстансом; false — один звичайний RDS-інстанс (aws_db_instance)"
  type        = bool
  default     = false
}

variable "engine" {
  description = "Тип БД: postgres або mysql. Для Aurora модуль сам використає aurora-postgresql / aurora-mysql"
  type        = string
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql"], var.engine)
    error_message = "engine має бути \"postgres\" або \"mysql\"."
  }
}

variable "engine_version" {
  description = "Версія рушія. PostgreSQL: напр. \"17.10\" (є і в RDS, і в Aurora). MySQL: напр. \"8.4.5\" для RDS або \"8.0.mysql_aurora.3.10.0\" для Aurora"
  type        = string
  default     = "17.10"
}

variable "parameter_group_family" {
  description = "Сімейство parameter group (напр. postgres17, aurora-postgresql17, mysql8.4). null — визначити автоматично з engine і engine_version"
  type        = string
  default     = null
}

variable "instance_class" {
  description = "Клас інстансу. null — db.t3.micro для RDS (Free Tier) або db.t4g.medium для Aurora (найменший підтримуваний)"
  type        = string
  default     = null
}

variable "multi_az" {
  description = "RDS: резервна копія в іншій зоні (Multi-AZ). Aurora: додатковий reader-інстанс, на який кластер перемикається при збої writer"
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# База і доступ
# ---------------------------------------------------------------------------
variable "db_name" {
  description = "Назва бази даних, яка створюється при запуску"
  type        = string
  default     = "app"
}

variable "username" {
  description = "Ім'я адміністратора (master user)"
  type        = string
  default     = "app_admin"
}

variable "password" {
  description = "Пароль адміністратора. null — AWS згенерує пароль і збереже його в Secrets Manager (рекомендовано: пароль не потрапляє в стан Terraform)"
  type        = string
  default     = null
  sensitive   = true
}

variable "port" {
  description = "Порт БД. null — стандартний: 5432 для PostgreSQL, 3306 для MySQL"
  type        = number
  default     = null
}

# ---------------------------------------------------------------------------
# Мережа
# ---------------------------------------------------------------------------
variable "vpc_id" {
  description = "VPC, у якій створюється Security Group бази"
  type        = string
}

variable "subnet_ids" {
  description = "Підмережі для DB Subnet Group (зазвичай приватні, щонайменше дві в різних зонах)"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Потрібно щонайменше дві підмережі в різних зонах доступності."
  }
}

variable "allowed_cidr_blocks" {
  description = "CIDR-блоки, з яких дозволено підключення до бази (напр. CIDR вашої VPC)"
  type        = list(string)
  default     = []
}

variable "allowed_security_group_ids" {
  description = "Security Group, з яких дозволено підключення (напр. SG вузлів EKS)"
  type        = list(string)
  default     = []
}

variable "publicly_accessible" {
  description = "Чи давати базі публічну адресу. Для продакшну — false"
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Базові параметри (parameter group)
# ---------------------------------------------------------------------------
variable "max_connections" {
  description = "Максимальна кількість одночасних з'єднань (max_connections)"
  type        = number
  default     = 100
}

variable "log_statement" {
  description = "PostgreSQL log_statement: none, ddl, mod або all. Для MySQL: all вмикає general_log, інші значення — вимикають"
  type        = string
  default     = "ddl"

  validation {
    condition     = contains(["none", "ddl", "mod", "all"], var.log_statement)
    error_message = "log_statement: none, ddl, mod або all."
  }
}

variable "work_mem" {
  description = "Пам'ять на одну операцію сортування/хешування, КБ. PostgreSQL: work_mem; MySQL: sort_buffer_size (переводиться в байти)"
  type        = number
  default     = 4096
}

variable "extra_parameters" {
  description = "Додаткові параметри parameter group: { назва = значення }. Застосовуються після перезапуску (pending-reboot)"
  type        = map(string)
  default     = {}
}

# ---------------------------------------------------------------------------
# Сховище, бекапи, обслуговування
# ---------------------------------------------------------------------------
variable "allocated_storage" {
  description = "Лише RDS: розмір диска, ГБ (Aurora масштабує сховище автоматично)"
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Лише RDS: межа автоматичного збільшення диска, ГБ. 0 — без автозбільшення"
  type        = number
  default     = 0
}

variable "storage_type" {
  description = "Лише RDS: тип диска (gp2, gp3, io1, io2)"
  type        = string
  default     = "gp3"
}

variable "storage_encrypted" {
  description = "Шифрувати дані на диску"
  type        = bool
  default     = true
}

variable "backup_retention_period" {
  description = "Скільки днів зберігати автоматичні бекапи (1–35; на Free Tier краще 1)"
  type        = number
  default     = 1
}

variable "deletion_protection" {
  description = "Захист від видалення. Для продакшну — true"
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "Не робити фінальний знімок при видаленні. Для навчального стенду — true, для продакшну — false"
  type        = bool
  default     = true
}

variable "apply_immediately" {
  description = "Застосовувати зміни одразу, а не у вікні обслуговування"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Теги для всіх ресурсів модуля"
  type        = map(string)
  default     = {}
}

variable "auto_minor_version_upgrade" {
  description = "Автоматично оновлювати мінорну версію у вікні обслуговування. false — версія лишається рівно engine_version (Terraform не намагатиметься її «відкотити»)"
  type        = bool
  default     = false
}

variable "allow_major_version_upgrade" {
  description = "Дозволити оновлення мажорної версії (напр. 17 → 18) при зміні engine_version"
  type        = bool
  default     = false
}
