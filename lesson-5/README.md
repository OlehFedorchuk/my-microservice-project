# Terraform: S3 backend, VPC, ECR

Terraform-проєкт, який розгортає в AWS (регіон `eu-west-2`):

- **S3-бакет + DynamoDB** — віддалене зберігання стейт-файлів Terraform із версіюванням і блокуванням;
- **VPC** — 3 публічні та 3 приватні підмережі, Internet Gateway, NAT Gateway, таблиці маршрутів;
- **ECR** — репозиторій для Docker-образів з автоматичним скануванням.

## Структура проєкту

```
lesson-5/
│
├── main.tf                  # Провайдер AWS і підключення модулів
├── backend.tf               # Бекенд для стейтів (S3 + DynamoDB)
├── outputs.tf               # Загальні вихідні дані з усіх модулів
│
├── modules/
│   ├── s3-backend/          # S3 та DynamoDB
│   │   ├── s3.tf            # S3-бакет, версіювання, шифрування, блокування публічного доступу
│   │   ├── dynamodb.tf      # Таблиця DynamoDB для блокування стейтів
│   │   ├── variables.tf     # Змінні модуля
│   │   └── outputs.tf       # URL/ім'я бакета, ім'я таблиці
│   │
│   ├── vpc/                 # Мережа
│   │   ├── vpc.tf           # VPC, підмережі, Internet Gateway, Elastic IP, NAT Gateway
│   │   ├── routes.tf        # Таблиці маршрутів і їх асоціації з підмережами
│   │   ├── variables.tf     # Змінні модуля
│   │   └── outputs.tf       # ID VPC, підмереж, шлюзів
│   │
│   └── ecr/                 # Реєстр контейнерів
│       ├── ecr.tf           # ECR-репозиторій і політика доступу
│       ├── variables.tf     # Змінні модуля
│       └── outputs.tf       # URL репозиторію
│
└── README.md
```

## Передумови

- Terraform `>= 1.5`
- AWS CLI з налаштованими обліковими даними (`aws configure`)
- Права на створення S3, DynamoDB, VPC/EC2, ECR

> **Ім'я бакета.** Імена S3-бакетів глобально унікальні. Замініть `terraform-state-lesson-5`
> на власне ім'я **в обох місцях**: `main.tf` (модуль `s3_backend`) та `backend.tf`.

## Запуск

Бекенд не може зберігати стейт у бакеті, якого ще не існує, тому перший запуск відбувається у два етапи.

### Етап 1 — створення бакета і таблиці (локальний стейт)

1. Закоментуйте весь блок `terraform { backend "s3" { ... } }` у `backend.tf`.
2. Виконайте:

```bash
terraform init
terraform plan
terraform apply
```

Буде створено всі ресурси, а стейт поки що збережеться локально у `terraform.tfstate`.

### Етап 2 — перенесення стейту в S3

1. Розкоментуйте блок у `backend.tf`.
2. Перенесіть локальний стейт у S3:

```bash
terraform init -migrate-state   # на запитання відповісти "yes"
```

Відтепер стейт зберігається у `s3://<bucket>/lesson-5/terraform.tfstate`, а DynamoDB
блокує його під час `plan`/`apply`, щоб двоє людей не змінювали інфраструктуру одночасно.

### Подальша робота

```bash
terraform init      # ініціалізація провайдерів, модулів і бекенду
terraform plan      # перегляд запланованих змін
terraform apply     # застосування змін
terraform output    # перегляд вихідних даних
```

### Видалення інфраструктури

Оскільки стейт лежить у бакеті, який теж керується цим проєктом, спершу поверніть стейт локально:

1. Закоментуйте блок у `backend.tf`.
2. Виконайте:

```bash
terraform init -migrate-state   # перенести стейт із S3 назад локально
terraform destroy
```

Для бакета та ECR увімкнено `force_destroy` / `force_delete`, тому вони видаляються разом із вмістом
(версіями стейтів і образами).

## Модулі

### `s3-backend`

| Ресурс                                               | Призначення                                                  |
| ---------------------------------------------------- | ------------------------------------------------------------ |
| `aws_s3_bucket`                                      | Бакет для стейт-файлів                                       |
| `aws_s3_bucket_versioning`                           | Версіювання — зберігає історію стейтів, дозволяє відкотитись |
| `aws_s3_bucket_server_side_encryption_configuration` | Шифрування AES256                                            |
| `aws_s3_bucket_public_access_block`                  | Повністю блокує публічний доступ                             |
| `aws_s3_bucket_ownership_controls`                   | Вимикає ACL, власник — власник бакета                        |
| `aws_dynamodb_table`                                 | Таблиця блокувань з ключем `LockID`, режим `PAY_PER_REQUEST` |

**Вхідні змінні:** `bucket_name`, `table_name`, `force_destroy`.
**Вихідні дані:** `s3_bucket_name`, `s3_bucket_arn`, `s3_bucket_url`, `dynamodb_table_name`.

### `vpc`

| Ресурс                        | Призначення                                                                         |
| ----------------------------- | ----------------------------------------------------------------------------------- |
| `aws_vpc`                     | VPC з CIDR `10.0.0.0/16`, увімкнено DNS                                             |
| `aws_subnet.public` ×3        | Публічні підмережі `10.0.1-3.0/24` у `eu-west-2a/b/c`, автопризначення публічних IP |
| `aws_subnet.private` ×3       | Приватні підмережі `10.0.4-6.0/24` у `eu-west-2a/b/c`                               |
| `aws_internet_gateway`        | Вихід в інтернет для публічних підмереж                                             |
| `aws_eip` + `aws_nat_gateway` | NAT у першій публічній підмережі — вихідний трафік для приватних підмереж           |
| `aws_route_table.public`      | `0.0.0.0/0 → Internet Gateway`, прив'язана до публічних підмереж                    |
| `aws_route_table.private`     | `0.0.0.0/0 → NAT Gateway`, прив'язана до приватних підмереж                         |

**Вхідні змінні:** `vpc_cidr_block`, `public_subnets`, `private_subnets`, `availability_zones`, `vpc_name`.
**Вихідні дані:** `vpc_id`, `vpc_cidr_block`, `public_subnet_ids`, `private_subnet_ids`,
`internet_gateway_id`, `nat_gateway_id`, `public_route_table_id`, `private_route_table_id`.

> NAT Gateway тарифікується погодинно.
> `terraform destroy` Видалення створеного.

### `ecr`

| Ресурс                      | Призначення                                                   |
| --------------------------- | ------------------------------------------------------------- |
| `aws_ecr_repository`        | Репозиторій з `scan_on_push = true` і шифруванням AES256      |
| `aws_ecr_repository_policy` | Дозволяє push/pull образів лише в межах поточного AWS-акаунта |

**Вхідні змінні:** `ecr_name`, `scan_on_push`, `image_tag_mutability`, `force_delete`.
**Вихідні дані:** `repository_url`, `repository_arn`, `repository_name`.

## Вихідні дані (кореневий `outputs.tf`)

`s3_bucket_name`, `s3_bucket_url`, `dynamodb_table_name`, `vpc_id`, `public_subnet_ids`,
`private_subnet_ids`, `internet_gateway_id`, `nat_gateway_id`, `ecr_repository_url`.
