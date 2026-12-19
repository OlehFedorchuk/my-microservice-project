# Універсальний Terraform-модуль бази даних: RDS або Aurora

Модуль `modules/rds` створює базу даних PostgreSQL або MySQL у двох режимах:

| `use_aurora`               | Що створюється                                                                                                        |
| -------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `false` (за замовчуванням) | одна **RDS-інстанс** (`aws_db_instance`)                                                                              |
| `true`                     | **Aurora Cluster** (`aws_rds_cluster`) + **writer** (`aws_rds_cluster_instance`), а при `multi_az = true` ще й reader |

В обох режимах модуль автоматично створює:

- **DB Subnet Group** — у яких підмережах працює база;
- **Security Group** — доступ лише на порт БД (5432 / 3306) і лише з дозволених CIDR або Security Group;
- **Parameter Group** з базовими параметрами `max_connections`, `log_statement`, `work_mem` (для Aurora — ще й cluster parameter group).

Модуль підключено в `main.tf` разом з рештою інфраструктури проєкту: VPC, EKS, ECR, Jenkins, Argo CD. База створюється в приватних підмережах VPC і доступна з кластера EKS.

```text
modules/rds/
├── shared.tf      # locals, DB Subnet Group, Security Group, Parameter Group
├── rds.tf         # aws_db_instance            (count = use_aurora ? 0 : 1)
├── aurora.tf      # aws_rds_cluster + writer   (count = use_aurora ? 1 : 0)
├── variables.tf   # усі змінні з типами, описами та дефолтами
└── outputs.tf     # однакові виводи для обох режимів
```

## Приклад використання

Звичайна RDS PostgreSQL (саме так модуль підключено в `main.tf`):

```hcl
module "rds" {
  source = "./modules/rds"

  name           = "django-db"
  use_aurora     = false
  engine         = "postgres"
  engine_version = "17.10"
  multi_az       = false

  db_name  = "django_db"
  username = "django_user"
  # password не задано → AWS згенерує його і збереже в Secrets Manager

  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = [module.vpc.vpc_cidr_block]

  max_connections = 100
  log_statement   = "ddl"
  work_mem        = 4096
}
```

Той самий модуль як Aurora-кластер з reader-ом в іншій зоні — змінюються лише два рядки:

```hcl
module "rds" {
  source = "./modules/rds"

  name       = "django-db"
  use_aurora = true   # ← Aurora
  multi_az   = true   # ← writer + reader

  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = [module.vpc.vpc_cidr_block]
}
```

Мінімальний виклик — лише мережа, решта береться з дефолтів (PostgreSQL 17.10, `db.t3.micro`, 20 ГБ gp3):

```hcl
module "db" {
  source     = "./modules/rds"
  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnet_ids
}
```

## Змінні

Обов'язкові лише `vpc_id` і `subnet_ids`, решта має значення за замовчуванням.

### Тип і розмір бази

| Змінна                   | Тип      | За замовчуванням | Опис                                                                                                                             |
| ------------------------ | -------- | ---------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| `name`                   | `string` | `"app-db"`       | префікс для всіх ресурсів: ідентифікатор інстансу/кластера, subnet group, security group, parameter group                        |
| `use_aurora`             | `bool`   | `false`          | `false` — RDS-інстанс, `true` — Aurora Cluster + writer                                                                          |
| `engine`                 | `string` | `"postgres"`     | `postgres` або `mysql`. Для Aurora модуль сам підставляє `aurora-postgresql` / `aurora-mysql`                                    |
| `engine_version`         | `string` | `"17.10"`        | версія рушія. 17.10 доступна і в RDS, і в Aurora PostgreSQL                                                                      |
| `parameter_group_family` | `string` | `null`           | сімейство parameter group. `null` — визначається автоматично: `postgres17`, `aurora-postgresql17`, `mysql8.4`, `aurora-mysql8.0` |
| `instance_class`         | `string` | `null`           | `null` — `db.t3.micro` для RDS (Free Tier) або `db.t4g.medium` для Aurora (найменший підтримуваний)                              |
| `multi_az`               | `bool`   | `false`          | RDS: резервна копія в іншій зоні. Aurora: додатковий reader-інстанс для автоматичного перемикання                                |

### База і доступ

| Змінна     | Тип                  | За замовчуванням | Опис                                                                                                    |
| ---------- | -------------------- | ---------------- | ------------------------------------------------------------------------------------------------------- |
| `db_name`  | `string`             | `"app"`          | база, яка створюється при запуску                                                                       |
| `username` | `string`             | `"app_admin"`    | ім'я адміністратора                                                                                     |
| `password` | `string` (sensitive) | `null`           | `null` — AWS генерує пароль і зберігає його в Secrets Manager, тож пароль не потрапляє в стан Terraform |
| `port`     | `number`             | `null`           | `null` — 5432 для PostgreSQL, 3306 для MySQL                                                            |

### Мережа

| Змінна                       | Тип            | За замовчуванням | Опис                                                                           |
| ---------------------------- | -------------- | ---------------- | ------------------------------------------------------------------------------ |
| `vpc_id`                     | `string`       | —                | VPC для Security Group (**обов'язкова**)                                       |
| `subnet_ids`                 | `list(string)` | —                | підмережі для DB Subnet Group, щонайменше дві в різних зонах (**обов'язкова**) |
| `allowed_cidr_blocks`        | `list(string)` | `[]`             | CIDR, з яких дозволено підключення (напр. CIDR VPC)                            |
| `allowed_security_group_ids` | `list(string)` | `[]`             | Security Group, з яких дозволено підключення (напр. SG вузлів EKS)             |
| `publicly_accessible`        | `bool`         | `false`          | публічна адреса бази                                                           |

### Параметри бази (parameter group)

| Змінна             | Тип           | За замовчуванням | PostgreSQL                                     | MySQL                                      |
| ------------------ | ------------- | ---------------- | ---------------------------------------------- | ------------------------------------------ |
| `max_connections`  | `number`      | `100`            | `max_connections`                              | `max_connections`                          |
| `log_statement`    | `string`      | `"ddl"`          | `log_statement`: `none`, `ddl`, `mod`, `all`   | `all` вмикає `general_log`, інше — вимикає |
| `work_mem`         | `number`      | `4096`           | `work_mem`, КБ                                 | `sort_buffer_size` (переводиться в байти)  |
| `extra_parameters` | `map(string)` | `{}`             | будь-які інші параметри `{ назва = значення }` | те саме                                    |

`log_statement` і `work_mem` існують лише в PostgreSQL, тому для MySQL модуль використовує найближчі за змістом параметри. `max_connections` у PostgreSQL статичний: нове значення застосовується після перезапуску бази.

### Сховище, бекапи, обслуговування

| Змінна                        | Тип           | За замовчуванням | Опис                                                                             |
| ----------------------------- | ------------- | ---------------- | -------------------------------------------------------------------------------- |
| `allocated_storage`           | `number`      | `20`             | лише RDS: диск, ГБ (Aurora масштабує сховище сама)                               |
| `max_allocated_storage`       | `number`      | `0`              | лише RDS: межа автозбільшення диска, `0` — вимкнено                              |
| `storage_type`                | `string`      | `"gp3"`          | лише RDS: `gp2`, `gp3`, `io1`, `io2`                                             |
| `storage_encrypted`           | `bool`        | `true`           | шифрування даних на диску                                                        |
| `backup_retention_period`     | `number`      | `1`              | днів зберігання автоматичних бекапів (1-35)                                      |
| `deletion_protection`         | `bool`        | `false`          | захист від видалення (у продакшні — `true`)                                      |
| `skip_final_snapshot`         | `bool`        | `true`           | не робити знімок при видаленні (у продакшні — `false`)                           |
| `apply_immediately`           | `bool`        | `true`           | застосовувати зміни одразу, а не у вікні обслуговування                          |
| `auto_minor_version_upgrade`  | `bool`        | `false`          | автооновлення мінорної версії. `false` — версія лишається рівно `engine_version` |
| `allow_major_version_upgrade` | `bool`        | `false`          | дозволити оновлення мажорної версії (17 → 18)                                    |
| `tags`                        | `map(string)` | `{}`             | теги для всіх ресурсів                                                           |

## Виводи

| Вивід                                                                                            | Опис                                         |
| ------------------------------------------------------------------------------------------------ | -------------------------------------------- |
| `endpoint`                                                                                       | адреса для підключення (для Aurora — writer) |
| `reader_endpoint`                                                                                | лише Aurora: адреса для читання              |
| `port`, `db_name`, `username`                                                                    | параметри підключення                        |
| `master_user_secret_arn`                                                                         | ARN секрету з паролем у Secrets Manager      |
| `engine`, `engine_version`, `instance_class`, `is_aurora`                                        | що саме створено                             |
| `security_group_id`, `subnet_group_name`, `parameter_group_name`, `cluster_parameter_group_name` | створені ресурси                             |

## Як змінити тип бази, engine, клас інстансу

| Що змінити             | Як                                                                                            | Що станеться                                                                                                                                            |
| ---------------------- | --------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **RDS → Aurora**       | `use_aurora = true` (у цьому проєкті: `terraform apply -var use_aurora=true`)                 | RDS-інстанс видаляється, створюється Aurora-кластер. **Дані не переносяться** — спершу зробіть бекап. На Free plan див. [Як перевірити](#як-перевірити) |
| **PostgreSQL → MySQL** | `engine = "mysql"`, `engine_version = "8.4.5"` (RDS) або `"8.0.mysql_aurora.3.10.0"` (Aurora) | нова база; parameter group і порт (3306) підбираються автоматично                                                                                       |
| **Мажорна версія**     | `engine_version = "18.4"` + `allow_major_version_upgrade = true`                              | створюється нова parameter group (`postgres18`), потім база оновлюється                                                                                 |
| **Клас інстансу**      | `instance_class = "db.t4g.small"`                                                             | інстанс змінює розмір на місці (кілька хвилин недоступності)                                                                                            |
| **Відмовостійкість**   | `multi_az = true`                                                                             | RDS: standby в іншій зоні; Aurora: додається reader                                                                                                     |
| **Розмір диска**       | `allocated_storage = 50` або `max_allocated_storage = 100`                                    | лише RDS, диск збільшується без простою                                                                                                                 |
| **Параметри**          | `max_connections`, `log_statement`, `work_mem` або `extra_parameters`                         | оновлюється parameter group                                                                                                                             |
| **Власний пароль**     | `password = var.db_password`                                                                  | замість Secrets Manager (пароль потрапить у стан Terraform)                                                                                             |

Доступні версії для вашого регіону:

```sh
aws rds describe-db-engine-versions --engine postgres --query 'DBEngineVersions[].EngineVersion' --output text
aws rds describe-db-engine-versions --engine aurora-postgresql --query 'DBEngineVersions[].EngineVersion' --output text
```

## Розгортання

Потрібні: AWS CLI, Terraform, kubectl.

**1. Змінні:**

```sh
cd lesson-db-module
cp terraform.tfvars.example terraform.tfvars    # заповніть github_*, app_repo_url, charts_repo_url
```

**2. Інфраструктура.** Блок `backend "s3"` у `backend.tf` має бути закоментований (бакета для стану ще немає):

```sh
terraform init
terraform apply -target=module.eks    # VPC + EKS
terraform apply                       # усе інше: RDS, ECR, S3-бекенд, Jenkins, Argo CD
```

Два запуски потрібні, бо провайдери `helm` і `kubernetes` беруть адресу кластера з виводів EKS, а до першого apply кластера ще немає.

**3. Стан у S3.** Розкоментуйте `backend "s3"` у `backend.tf`:

```sh
terraform init -migrate-state
```

## Як перевірити

**1. Модуль створив усі ресурси** — базу, DB Subnet Group, Security Group і Parameter Group:

```sh
terraform state list | grep module.rds
```

```text
module.rds.aws_db_instance.this[0]
module.rds.aws_db_parameter_group.this
module.rds.aws_db_subnet_group.this
module.rds.aws_security_group.this
module.rds.aws_vpc_security_group_egress_rule.all
module.rds.aws_vpc_security_group_ingress_rule.cidr[0]
```

```sh
terraform output | grep rds_
# rds_engine    = "postgres 17.10"
# rds_is_aurora = false
```

**2. Параметри застосовані і база доступна з кластера.** База працює лише всередині VPC, тому підключаємося тимчасовим подом.

Підключіть kubectl до кластера:

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
```

Прочитайте пароль із Secrets Manager у змінну (на екран він не виводиться):

```sh
DB_PASS=$(aws secretsmanager get-secret-value --region eu-west-2 --secret-id "$(terraform output -raw rds_secret_arn)" \
  --query SecretString --output text | python3 -c 'import sys,json; print(json.load(sys.stdin)["password"])')
```

Запустіть `psql` у кластері:

```sh
kubectl run psql --rm -i --restart=Never --image=postgres:17 \
  --env="PGPASSWORD=$DB_PASS" --env="PGHOST=$(terraform output -raw rds_endpoint)" \
  --command -- sh -c 'sleep 3; psql "user=django_user dbname=django_db sslmode=require" \
  -c "SHOW max_connections;" -c "SHOW log_statement;" -c "SHOW work_mem;"'
```

Очікуваний результат — значення з parameter group модуля (`sleep 3` дає kubectl час під'єднатися до пода, інакше вивід може загубитися):

```text
 max_connections
-----------------
 100

 log_statement
---------------
 ddl

 work_mem
----------
 4MB
```

**3. Перемикач RDS → Aurora:**

```sh
terraform plan -var use_aurora=true
```

У плані: видаляється `aws_db_instance.this[0]`, створюються `aws_rds_cluster.this[0]`, `aws_rds_cluster_instance.writer[0]`, `aws_rds_cluster_parameter_group.this[0]` і нова `aws_db_parameter_group.this` (сімейство `aurora-postgresql17`). Subnet Group і Security Group лишаються ті самі. Застосувати — `terraform apply -var use_aurora=true`, повернутися до RDS — `terraform apply`.

> **Free plan.** На акаунті з Free plan AWS не дає створити Aurora через API: `FreeTierRestrictionError: To use Aurora clusters with free plan accounts you need to set WithExpressConfiguration`. Тому на Free plan перемикач перевіряється планом, а для реального Aurora-кластера потрібен Paid plan (`db.t4g.medium` ≈ $0.1/год — видаляйте одразу після перевірки). RDS `db.t3.micro` з 20 ГБ входить у Free Tier.

**4. Jenkins і Argo CD.** Обидва не відкриті в інтернет (ClusterIP), доступ через port-forward — кожна команда в окремому терміналі, термінал лишається відкритим:

Термінал 1 — Jenkins, http://localhost:8080:

```sh
kubectl -n jenkins port-forward svc/jenkins 8080:8080
```

Термінал 2 — Argo CD, http://localhost:8081:

```sh
kubectl -n argocd port-forward svc/argocd-server 8081:80
```

Термінал 3 (з теки `lesson-db-module`) — паролі, логін `admin`. Jenkins:

```sh
eval "$(terraform output -raw jenkins_admin_password_command)"; echo
```

Пароль Argo CD:

```sh
eval "$(terraform output -raw argocd_admin_password_command)"; echo
```

Django бере секрети з Secret і використовує под `db`. Створіть файл `~/django-secrets.env` (поза проєктом):

```text
DJANGO_SECRET_KEY=довгий-випадковий-рядок
POSTGRES_PASSWORD=надійний-пароль
```

```sh
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django get configmap django-config     # створює Argo CD — дочекайтеся появи
kubectl apply -f k8s/postgres.yaml
```

У Jenkins: job `django-ci-cd` → **Build Now**. Успішний білд — зелені етапи **Build & Push (Kaniko)** і **Update Helm chart**. Після нього в Argo CD:

```sh
kubectl -n argocd get applications     # django   Synced   Healthy
kubectl -n django get pods             # django і db — Running
```

До першої збірки поди `django` у стані `ImagePullBackOff`: ECR ще порожній, це нормально.

## Видалення

```sh
kubectl -n argocd delete application django
kubectl delete namespace django          # видаляє LoadBalancer Django, інакше VPC не видалиться
# закоментуйте backend "s3" у backend.tf — стан повернеться з S3 у локальний файл,
# бо бакет S3 теж буде видалено
terraform init -migrate-state
terraform destroy
```
