# Фінальний проєкт: DevOps-інфраструктура на AWS

Terraform розгортає в AWS повний цикл для Django-застосунку: мережу, кластер Kubernetes, реєстр образів, базу даних, CI/CD і моніторинг.

| Компонент | Що робить | Де описано |
| --- | --- | --- |
| **VPC** | 3 публічні підмережі (NAT Gateway, LoadBalancer) і 3 приватні (вузли EKS, RDS) у трьох зонах | `modules/vpc` |
| **EKS** | Kubernetes 1.37, 2–4 вузли `m7i-flex.large` у приватних підмережах, EBS CSI Driver, OIDC для IRSA | `modules/eks` |
| **ECR** | репозиторій `django-app` для образів, сканування при push, незмінні теги | `modules/ecr` |
| **RDS** | PostgreSQL 17 (`db.t3.micro`) або Aurora (`use_aurora = true`), parameter group, доступ лише з EKS | `modules/rds` |
| **Jenkins** | збирає образ Kaniko, пушить в ECR, оновлює тег у Helm-чарті | `modules/jenkins`, `Django/Jenkinsfile` |
| **Argo CD** | стежить за репозиторієм з чартом і розгортає Django | `modules/argo_cd` |
| **Prometheus + Grafana** | збирають і показують метрики кластера та застосунку | `modules/monitoring` |
| **S3 + DynamoDB** | віддалений стан Terraform і блокування | `modules/s3-backend`, `backend.tf` |

```text
 розробник ──git push──▶ GitHub: my-microservice-project (final-project/Django)
                                   │ Jenkins опитує кожні 2 хв
                                   ▼
 ┌──────────────────────────── EKS (приватні підмережі) ────────────────────────────┐
 │  Jenkins ──Kaniko──▶ ECR            Argo CD ◀── GitHub: django-app-charts         │
 │     └── оновлює тег у django-app-charts ──┘ │                                     │
 │                                             ▼ sync                                │
 │  Prometheus ◀── метрики ── Django (Deployment + HPA) ──5432──▶ RDS PostgreSQL     │
 │      └──▶ Grafana                           ▲                                     │
 └─────────────────────────────────────────────┼─────────────────────────────────────┘
                                   LoadBalancer (публічні підмережі) ◀── користувачі
```

## Структура

```text
final-project/
├── main.tf, backend.tf, outputs.tf, variables.tf
├── modules/
│   ├── s3-backend/   s3.tf, dynamodb.tf, variables.tf, outputs.tf
│   ├── vpc/          vpc.tf, routes.tf, variables.tf, outputs.tf
│   ├── ecr/          ecr.tf, variables.tf, outputs.tf
│   ├── eks/          eks.tf, aws_ebs_csi_driver.tf, variables.tf, outputs.tf
│   ├── rds/          rds.tf, aurora.tf, shared.tf, variables.tf, outputs.tf
│   ├── jenkins/      jenkins.tf, variables.tf, providers.tf, values.yaml, outputs.tf
│   ├── argo_cd/      jenkins.tf, variables.tf, providers.tf, values.yaml, outputs.tf, charts/
│   └── monitoring/   monitoring.tf, variables.tf, providers.tf, values.yaml, outputs.tf
├── charts/django-app/  Chart.yaml, values.yaml, templates/ (deployment, service, configmap, hpa)
└── Django/
    ├── app/            код Django (manage.py, config/, requirements.txt)
    ├── Dockerfile
    ├── Jenkinsfile
    └── docker-compose.yaml   локальний запуск: Django + PostgreSQL + nginx
```

## Безпека

- **Мережа.** Вузли EKS і RDS — у приватних підмережах без публічних адрес; вихід в інтернет через NAT Gateway. Назовні відкритий лише LoadBalancer застосунку.
- **Security Groups.** База приймає з'єднання на порт 5432 тільки від Security Group кластера EKS (`allowed_security_group_ids`), а не від усієї VPC.
- **IAM.** Jenkins пушить в ECR через IRSA: ServiceAccount `jenkins-sa` отримує роль лише з правами на push у свій репозиторій, без статичних ключів AWS. Вузли EKS мають лише стандартні політики (worker, CNI, читання ECR).
- **Доступ до сервісів.** Jenkins, Argo CD, Grafana і Prometheus — `ClusterIP`, доступні тільки через `kubectl port-forward`.
- **Секрети.** Пароль RDS, `DJANGO_SECRET_KEY` і пароль Grafana генерує Terraform (`random_password`) і передає в кластер як Kubernetes Secret. GitHub-токен — лише в `terraform.tfvars`, який не потрапляє в Git. Сховище стану в S3 шифрується, публічний доступ заблоковано.

## Моніторинг і автомасштабування

- **Prometheus + Grafana** (`kube-prometheus-stack`) у namespace `monitoring`: метрики вузлів (node-exporter), об'єктів Kubernetes (kube-state-metrics) і контейнерів; Grafana з готовими дашбордами.
- **HPA**: Django масштабується від 2 до 6 подів при завантаженні CPU понад 70%. Метрики для HPA дає Metrics Server.
- **Node group** EKS може рости від 2 до 4 вузлів.

## Розгортання

Потрібні: AWS CLI, Terraform ≥ 1.5, kubectl, GitHub PAT (classic) зі scope `repo` і репозиторій `django-app-charts` з чартом (за ним стежить Argo CD, у нього Jenkins пушить новий тег образу). Якщо його ще немає:

```sh
mkdir -p django-app-charts/charts
cp -r my-microservice-project/final-project/charts/django-app django-app-charts/charts/
cd django-app-charts
git init -b main && git add . && git commit -m "django-app Helm chart"
git remote add origin https://github.com/<github-user>/django-app-charts.git
git push -u origin main
```

**1. Змінні:**

```sh
cd my-microservice-project/final-project
cp terraform.tfvars.example terraform.tfvars    # заповніть github_*, app_repo_url, charts_repo_url
```

**2. Інфраструктура.** Блок `backend "s3"` у `backend.tf` закоментований (бакета для стану ще немає):

```sh
terraform init
terraform apply -target=module.eks    # VPC + EKS, ~15 хв
terraform apply                       # RDS, ECR, S3, Jenkins, Argo CD, Prometheus, Grafana, ~15 хв
```

Два запуски потрібні, бо провайдери `helm` і `kubernetes` беруть адресу кластера з виводів EKS, а до першого apply кластера ще немає.

**3. Стан у S3.** Розкоментуйте `backend "s3"` у `backend.tf`:

```sh
terraform init -migrate-state
```

**4. kubectl:**

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl get nodes                     # 2 вузли Ready
```

## Перевірка

### Стан компонентів

```sh
kubectl get all -n jenkins
kubectl get all -n argocd
kubectl get all -n monitoring
```

Усі поди мають бути `Running`.

### Доступ до сервісів

Кожен `port-forward` займає термінал, тому запускайте їх в окремих вікнах і не закривайте.

Jenkins — http://localhost:8080:

```sh
kubectl port-forward svc/jenkins 8080:8080 -n jenkins
```

Argo CD — http://localhost:8081 (сервер працює без TLS, тому `http`):

```sh
kubectl port-forward svc/argocd-server 8081:443 -n argocd
```

Grafana — http://localhost:3000:

```sh
kubectl port-forward svc/grafana 3000:80 -n monitoring
```

Паролі (логін скрізь `admin`), з теки `final-project`:

```sh
eval "$(terraform output -raw jenkins_admin_password_command)"; echo
eval "$(terraform output -raw argocd_admin_password_command)"; echo
eval "$(terraform output -raw grafana_admin_password_command)"; echo
```

### CI/CD: Jenkins + Argo CD

1. У Jenkins відкрийте job `django-ci-cd` → **Build Now**. Далі збірки запускаються самі після кожного коміту в `main` (Jenkins перевіряє репозиторій кожні 2 хвилини).
2. Успішна збірка — зелені етапи **Build & Push (Kaniko)** і **Update Helm chart**; у `django-app-charts` з'являється коміт `ci: django image tag -> ...`.
3. Argo CD протягом хвилини синхронізує новий тег:

```sh
kubectl -n argocd get applications     # django   Synced   Healthy
kubectl -n django get pods             # django — Running
```

До першої збірки поди `django` у стані `ImagePullBackOff`: ECR ще порожній, це очікувано.

### Застосунок і база даних

Django підключається до RDS: адресу, логін і пароль бере з Secret `django-secrets`, який створив Terraform. Створіть таблиці і адміністратора:

```sh
kubectl -n django exec deploy/django -- python manage.py migrate
kubectl -n django exec -it deploy/django -- python manage.py createsuperuser
```

Перевірити, що застосунок працює саме з RDS і з параметрами модуля:

```sh
kubectl -n django exec deploy/django -- python manage.py shell -c "
from django.db import connection
c = connection.cursor()
print(connection.settings_dict['HOST'])
for p in ('max_connections', 'log_statement', 'work_mem'):
    c.execute('SHOW ' + p); print(p, c.fetchone()[0])"
```

Очікувано: адреса `django-db.xxxx.eu-west-2.rds.amazonaws.com`, `max_connections 100`, `log_statement ddl`, `work_mem 4MB`.

Адреса застосунку (`http://<EXTERNAL-IP>/admin/`):

```sh
kubectl -n django get svc django
```

### Моніторинг

У Grafana відкрийте **Dashboards** і знайдіть пошуком:

- **Kubernetes / Compute Resources / Cluster** — CPU і пам'ять усього кластера;
- **Kubernetes / Compute Resources / Namespace (Pods)** → namespace `django` — навантаження подів Django;
- **Node Exporter / Nodes** — стан вузлів EKS.

Prometheus напряму (http://localhost:9090, **Status → Targets** — усі цілі `UP`):

```sh
kubectl port-forward svc/monitoring-prometheus 9090:9090 -n monitoring
```

### Автомасштабування

```sh
kubectl -n django get hpa              # django   cpu: x%/70%   2   6
```

Навантаження для перевірки (зупинити — Ctrl+C):

```sh
kubectl -n django run load --rm -i --restart=Never --image=busybox:1.37 -- \
  sh -c 'while true; do wget -q -O- http://django/admin/login/ >/dev/null; done'
```

За 1–3 хвилини `kubectl -n django get hpa` покаже зростання CPU і кількості подів, а в Grafana на дашборді namespace `django` з'являться нові поди.

## Модуль бази даних

| Змінна | За замовчуванням | Опис |
| --- | --- | --- |
| `use_aurora` | `false` | `false` — RDS-інстанс, `true` — Aurora-кластер + writer |
| `engine` / `engine_version` | `postgres` / `17.10` | рушій і версія (`mysql` теж підтримується) |
| `instance_class` | `null` | `db.t3.micro` для RDS, `db.t4g.medium` для Aurora |
| `multi_az` | `false` | RDS: standby в іншій зоні; Aurora: reader-інстанс |
| `max_connections`, `log_statement`, `work_mem` | `100`, `ddl`, `4096` | параметри parameter group |

Перемкнути на Aurora: `terraform apply -var use_aurora=true`. На акаунті з AWS Free plan Aurora створити не можна (`FreeTierRestrictionError`), тому там перемикання перевіряється через `terraform plan -var use_aurora=true`.

## Видалення

```sh
kubectl -n argocd delete application django   # видаляє LoadBalancer Django, інакше VPC не видалиться
# закоментуйте backend "s3" у backend.tf — стан повернеться з S3 у локальний файл,
# бо бакет S3 теж буде видалено
terraform init -migrate-state
terraform destroy
```

Після `destroy` S3-бакета і DynamoDB-таблиці для стану вже немає, тож наступне розгортання знову починається з кроку 2 (із закоментованим `backend "s3"`).

> **Вартість.** EKS (~$0.10/год), NAT Gateway (~$0.05/год) і LoadBalancer платні навіть на Free Tier. Видаляйте інфраструктуру одразу після перевірки.
