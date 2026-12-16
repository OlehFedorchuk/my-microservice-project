# CI/CD для Django: Jenkins + Helm + Terraform + Argo CD

Terraform створює VPC, EKS, ECR і S3-бекенд, а також встановлює через Helm **Jenkins** і **Argo CD**. Після `git push` образ збирається і розгортається в кластері без ручних кроків.

Код застосунку і Helm-чарт лежать у **двох різних репозиторіях**:

| Репозиторій | Що містить | Хто використовує |
| --- | --- | --- |
| `my-microservice-project` | `django-docker/` (код + Dockerfile), `lesson-8-9/` (Terraform, Jenkinsfile) | Jenkins збирає образ |
| `django-app-charts` | `charts/django-app/` (Helm-чарт) | Jenkins пушить новий тег, Argo CD стежить за змінами |

```text
git push у my-microservice-project (django-docker/)
        │
        ▼
Jenkins: pod-агент (Kaniko + Git)
  1. Kaniko збирає образ з django-docker/Dockerfile
  2. push в ECR з тегом v1.0.<build>-<sha>
  3. клонує django-app-charts, sed оновлює image.tag у charts/django-app/values.yaml
  4. git commit + push у main репозиторію django-app-charts
        │
        ▼
Argo CD (Application "django", auto-sync + prune + selfHeal)
  стежить за django-app-charts → бачить новий коміт → застосовує чарт у namespace django
        │
        ▼
EKS: Deployment / Service (LoadBalancer) / ConfigMap / HPA
```

- **Регіон:** `eu-west-2`, **кластер:** `django-eks`, 2 вузли `m7i-flex.large` (Free Tier)
- **ECR:** `django-app`, теги незмінні (`IMMUTABLE`): кожна збірка отримує новий тег
- Jenkins пушить лише в репозиторій з чартом, тому його коміти не запускають нову збірку

> EKS, вузли, NAT Gateway і LoadBalancer-и платні. Після перевірки виконайте «Видалення ресурсів».

## Структура

```text
my-microservice-project/
├── django-docker/                ← код Django + Dockerfile (контекст збірки Kaniko)
└── lesson-8-9/
    ├── main.tf  backend.tf  outputs.tf  variables.tf  terraform.tfvars.example
    ├── Jenkinsfile
    ├── k8s/postgres.yaml         ← тимчасова PostgreSQL для Django
    ├── modules/
    │   ├── s3-backend/   s3.tf, dynamodb.tf
    │   ├── vpc/          vpc.tf, routes.tf
    │   ├── ecr/          ecr.tf
    │   ├── eks/          eks.tf, aws_ebs_csi_driver.tf
    │   ├── jenkins/      jenkins.tf, providers.tf, values.yaml
    │   └── argo_cd/      jenkins.tf, providers.tf, values.yaml
    │       └── charts/   Chart.yaml, values.yaml, templates/{application,repository}.yaml
    └── charts/django-app/
        ├── Chart.yaml  values.yaml
        └── templates/ (deployment, service, configmap, hpa)

django-app-charts/                ← окремий репозиторій, за ним стежить Argo CD
└── charts/django-app/
    ├── Chart.yaml  values.yaml   ← image.tag оновлює Jenkins
    └── templates/ (deployment, service, configmap, hpa)
```

`lesson-8-9/charts/django-app/` — вихідна версія чарта, з якої створюється репозиторій `django-app-charts` (див. крок 1).

## 1. Застосування Terraform

Потрібні: AWS CLI, Terraform, kubectl, Helm і GitHub Personal Access Token (classic) зі scope `repo`.

Створіть на GitHub порожній репозиторій **`django-app-charts`** (без README) і перенесіть у нього чарт (з теки, де лежить `my-microservice-project`):

```sh
mkdir -p django-app-charts/charts
cp -r my-microservice-project/lesson-8-9/charts/django-app django-app-charts/charts/
cd django-app-charts
git init -b main && git add . && git commit -m "django-app Helm chart"
git remote add origin https://github.com/<github-user>/django-app-charts.git
git push -u origin main
```

```sh
cd ../my-microservice-project/lesson-8-9
cp terraform.tfvars.example terraform.tfvars   # github_username, github_token, URL обох репозиторіїв
```

`terraform.tfvars` у `.gitignore`, токен не потрапляє в Git.

Блок `backend "s3"` у `backend.tf` має бути **закоментований** (бакета ще немає):

```sh
terraform init
terraform validate

# Спершу мережа, ECR і кластер: провайдерам kubernetes/helm потрібна адреса кластера
terraform apply -target=module.vpc -target=module.s3_backend -target=module.ecr -target=module.eks

# Потім Metrics Server, Jenkins і Argo CD
terraform apply
```

Перенесіть стан у S3: розкоментуйте `backend "s3"` у `backend.tf` і виконайте:

```sh
terraform init -migrate-state
```

Підключіть kubectl:

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl get nodes
```

### Secret і PostgreSQL для Django

Паролі не зберігаються в Git. Створіть файл `~/django-secrets.env` **поза проєктом**:

```text
DJANGO_SECRET_KEY=довгий-випадковий-ключ
POSTGRES_PASSWORD=надійний-пароль
```

```sh
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" --dry-run=client -o yaml | kubectl apply -f -

# тимчасова PostgreSQL (бере змінні з ConfigMap django-config, який створює Argo CD)
kubectl apply -f k8s/postgres.yaml
kubectl -n django rollout status deployment/db --timeout=180s
```

## 2. Перевірка Jenkins job

```sh
terraform output jenkins_url
eval "$(terraform output -raw jenkins_admin_password_command)"; echo   # пароль admin
```

Через JCasC автоматично створюються креденшел `github-token` і pipeline-job **`django-ci-cd`**. Job бере `lesson-8-9/Jenkinsfile` з гілки `main`.

Агент збірки — тимчасовий pod з контейнерами `kaniko` і `git`, ServiceAccount `jenkins-sa`. Права на push в ECR він отримує через IRSA, без статичних AWS-ключів.

Збірку запускає будь-який ваш коміт у `main` репозиторію `my-microservice-project`, наприклад зміна тексту сторінки в `django-docker/config/urls.py` (через PR у `main`). Jenkins перевіряє репозиторій кожні 2 хвилини.

Успішний білд: етапи **Build & Push (Kaniko)** і **Update Helm chart** зелені. Результат:

```sh
# новий тег в ECR
aws ecr describe-images --region eu-west-2 --repository-name django-app \
  --query 'sort_by(imageDetails,&imagePushedAt)[-1].imageTags'
```

У репозиторії `django-app-charts` з'являється коміт `ci: django image tag -> v1.0.N-xxxxxxx [skip ci]`.

## 3. Результат в Argo CD

```sh
terraform output argocd_url
eval "$(terraform output -raw argocd_admin_password_command)"; echo   # пароль admin
```

Application `django` стежить за `charts/django-app` у гілці `main` репозиторію `django-app-charts` (auto-sync, `prune`, `selfHeal`, опитування Git кожні 60 с). Після коміту Jenkins застосунок переходить у **Synced / Healthy** з новим образом:

```sh
kubectl -n argocd get applications
kubectl -n django get deploy django -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
kubectl -n django get svc django     # http://<EXTERNAL-IP>/admin/
```

Міграції та адміністратор Django (після першого успішного білда, коли поди `django` у стані `Running`):

```sh
kubectl -n django exec deployment/django -- python manage.py migrate
kubectl -n django exec -it deployment/django -- python manage.py createsuperuser
```

Відкрийте `http://<EXTERNAL-IP>/admin/` (саме `http`).

## Видалення ресурсів

Спершу видаліть застосунок, щоб зник його LoadBalancer (інакше VPC не видалиться):

```sh
kubectl -n argocd delete application django
kubectl delete namespace django
```

Закоментуйте `backend "s3"` у `backend.tf` і виконайте:

```sh
terraform init -migrate-state
terraform destroy
```
