# DevOps-інфраструктура на AWS

Terraform розгортає: VPC, EKS, ECR, RDS (PostgreSQL), Jenkins, Argo CD, Prometheus і Grafana.

- **CI/CD:** коміт у `main` → Jenkins збирає образ (Kaniko) і пушить в ECR → оновлює тег у репозиторії `django-app-charts` → Argo CD розгортає Django в EKS.
- **Застосунок:** Django працює через gunicorn від непривілейованого користувача.
- **Безпека:** вузли EKS і RDS у приватних підмережах; Kubernetes API доступний лише з дозволених IP (`cluster_public_access_cidrs`); RDS приймає з'єднання лише від Security Group кластера; Jenkins пушить в ECR через IAM-роль (IRSA), без ключів; паролі генерує Terraform і передає в кластер як Secret; Jenkins, Argo CD і Grafana доступні лише через port-forward.
- **Моніторинг і масштабування:** Prometheus + Grafana (namespace `monitoring`), HPA для Django (2-6 подів при CPU > 70%).

## Архітектура

```mermaid
flowchart LR
    dev([Розробник]) -- git push --> app[(GitHub<br/>my-microservice-project)]
    jenkins -- оновлює тег --> charts[(GitHub<br/>django-app-charts)]

    subgraph AWS["AWS, eu-west-2"]
        ecr[(ECR<br/>django-app)]
        s3[(S3 + DynamoDB<br/>стан Terraform)]
        subgraph VPC["VPC 10.0.0.0/16"]
            subgraph PUB["Публічні підмережі"]
                lb[LoadBalancer]
                nat[NAT Gateway]
            end
            subgraph PRIV["Приватні підмережі"]
                subgraph EKS["EKS"]
                    jenkins[Jenkins + Kaniko]
                    argocd[Argo CD]
                    django[Django + HPA]
                    mon[Prometheus + Grafana]
                end
                rds[(RDS PostgreSQL)]
            end
        end
    end

    app -- опитування --> jenkins
    jenkins -- push образу, IRSA --> ecr
    charts -- стежить --> argocd
    argocd -- розгортає --> django
    ecr -- pull --> django
    django -- 5432, лише з SG кластера --> rds
    mon -- метрики --> django
    users([Користувачі]) -- HTTP --> lb --> django
    EKS -- вихід в інтернет --> nat
```

## Структура

```text
final-project/
├── main.tf, backend.tf, outputs.tf, variables.tf
├── modules/
│   ├── s3-backend/   S3 + DynamoDB для стану Terraform
│   ├── vpc/          VPC, публічні/приватні підмережі, NAT, маршрути
│   ├── ecr/          репозиторій образів
│   ├── eks/          кластер, node group, EBS CSI Driver
│   ├── rds/          RDS або Aurora (use_aurora), subnet/security/parameter group
│   ├── jenkins/      Helm-реліз Jenkins
│   ├── argo_cd/      Helm-реліз Argo CD + charts/ з Application і Repository
│   └── monitoring/   Helm-реліз kube-prometheus-stack (Prometheus + Grafana)
├── charts/django-app/  Helm-чарт застосунку (deployment, service, configmap, hpa)
└── Django/             app/, Dockerfile, Jenkinsfile, docker-compose.yaml
```

## Розгортання

Потрібні: AWS CLI, Terraform, kubectl, GitHub-токен (classic) зі scope `repo`.

**1. Репозиторій з чартом.** Argo CD стежить за окремим репозиторієм `django-app-charts`, а Jenkins пушить у нього новий тег образу. Створіть його один раз:

```sh
mkdir -p django-app-charts/charts
cp -r my-microservice-project/final-project/charts/django-app django-app-charts/charts/
cd django-app-charts
git init -b main && git add . && git commit -m "django-app Helm chart"
git remote add origin https://github.com/<github-user>/django-app-charts.git
git push -u origin main
```

**2. Змінні:**

```sh
cd my-microservice-project/final-project
cp terraform.tfvars.example terraform.tfvars    # заповніть github_*, app_repo_url, charts_repo_url
curl -s https://checkip.amazonaws.com           # ваша IP → cluster_public_access_cidrs = ["x.x.x.x/32"]
```

Якщо ваша IP зміниться, kubectl і Terraform не підключаться до кластера: оновіть `cluster_public_access_cidrs` і виконайте `terraform apply -target=module.eks` (цей модуль працює лише з AWS API).

**3. Інфраструктура.** Блок `backend "s3"` у `backend.tf` має бути закоментований:

```sh
terraform init
terraform validate
terraform apply -target=module.eks    # VPC + EKS, ~15 хв
terraform apply                       # усе інше, ~15 хв
```

Перший apply створює кластер, бо без нього провайдери `helm` і `kubernetes` не можуть підключитися.

**4. Стан у S3.** Розкоментуйте `backend "s3"` у `backend.tf`:

```sh
terraform init -migrate-state         # на питання про копіювання стану — yes
```

**5. kubectl:**

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl get all -n jenkins
kubectl get all -n argocd
kubectl get all -n monitoring
```

## Перевірка

`port-forward` працює, поки відкритий термінал, тому кожен запускайте в **окремому терміналі** і не закривайте. Решту команд виконуйте в основному терміналі з теки `final-project`.

Паролі (логін скрізь `admin`):

```sh
eval "$(terraform output -raw jenkins_admin_password_command)"; echo
eval "$(terraform output -raw argocd_admin_password_command)"; echo
eval "$(terraform output -raw grafana_admin_password_command)"; echo
```

**Jenkins** — http://localhost:8080. Job `django-ci-cd` → **Build Now**.

```sh
# Термінал 1
kubectl port-forward svc/jenkins 8080:8080 -n jenkins
```

**Argo CD** — http://localhost:8081. Після збірки застосунок `django` стає `Synced` / `Healthy`.

```sh
# Термінал 2
kubectl port-forward svc/argocd-server 8081:443 -n argocd
```

**Django.** Таблиці в RDS, адміністратор і адреса застосунку (`http://<EXTERNAL-IP>/admin/`):

```sh
kubectl -n django exec deploy/django -- python manage.py migrate
kubectl -n django exec -it deploy/django -- python manage.py createsuperuser
kubectl -n django get svc django
```

**Grafana** — http://localhost:3000. Dashboards → **Kubernetes / Compute Resources / Namespace (Pods)**, namespace `django`.

```sh
# Термінал 3
kubectl port-forward svc/grafana 3000:80 -n monitoring
```

**Автомасштабування.** Навантаження — в окремому терміналі, HPA — в основному:

```sh
# Термінал 4
kubectl -n django run load --rm -i --restart=Never --image=busybox:1.37 -- \
  sh -c 'while true; do wget -q -O- http://django/admin/login/ >/dev/null; done'
```

```sh
# Основний термінал
kubectl -n django get hpa -w          # кількість подів зростає понад 2
```

Після тесту: Ctrl+C і `kubectl -n django delete pod load`.

## Видалення

```sh
kubectl -n argocd delete application django   # прибирає LoadBalancer, інакше VPC не видалиться
# закоментуйте backend "s3" у backend.tf (бакет зі станом теж буде видалено)
terraform init -migrate-state                 # yes
terraform destroy
```

> EKS, NAT Gateway і LoadBalancer платні — видаляйте інфраструктуру одразу після перевірки.
