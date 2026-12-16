# CI/CD для Django: Jenkins + Helm + Terraform + Argo CD

Terraform створює VPC, EKS, ECR і S3-бекенд, а також встановлює через Helm **Jenkins** і **Argo CD**. Після `git push` образ збирається і розгортається в кластері без ручних кроків.

```text
git push (django-docker/)
        │
        ▼
Jenkins: pod-агент (Kaniko + Git)
  1. Kaniko збирає образ з django-docker/Dockerfile
  2. push в ECR з тегом v1.0.<build>-<sha>
  3. sed оновлює image.tag у lesson-8-9/charts/django-app/values.yaml
  4. git commit "[skip ci]" + push у main
        │
        ▼
Argo CD (Application "django", auto-sync + prune + selfHeal)
  бачить новий коміт → застосовує чарт у namespace django
        │
        ▼
EKS: Deployment / Service (LoadBalancer) / ConfigMap / HPA
```

- **Регіон:** `eu-west-2`, **кластер:** `django-eks`, 2 вузли `m7i-flex.large` (Free Tier)
- **ECR:** `django-app`, теги незмінні (`IMMUTABLE`): кожна збірка отримує новий тег
- Коміти Jenkins позначені `[skip ci]`, тому не запускають нову збірку (немає нескінченного циклу)

> EKS, вузли, NAT Gateway і LoadBalancer-и платні. Після перевірки виконайте «Видалення ресурсів».

## Структура

```text
my-microservice-project/
├── django-docker/                ← код Django + Dockerfile (контекст збірки Kaniko)
└── lesson-8-9/
    ├── main.tf  backend.tf  outputs.tf  variables.tf  terraform.tfvars.example
    ├── Jenkinsfile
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
```

## 1. Застосування Terraform

Потрібні: AWS CLI, Terraform, kubectl, Helm і GitHub Personal Access Token (classic) зі scope `repo`.

```sh
cd lesson-8-9
cp terraform.tfvars.example terraform.tfvars   # github_username, github_token, URL репозиторію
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

Несекретні змінні (`POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_HOST`, `DEBUG`, `ALLOWED_HOSTS`) лежать у `charts/django-app/values.yaml` і потрапляють у ConfigMap `django-config`. Паролі зберігаються в Secret, який створюється вручну.

Створіть файл `~/django-secrets.env` **поза проєктом**:

```text
DJANGO_SECRET_KEY=довгий-випадковий-ключ
POSTGRES_PASSWORD=надійний-пароль
```

```sh
chmod 600 "$HOME/django-secrets.env"
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" \
  --dry-run=client -o yaml | kubectl apply -f -
```

Тимчасова PostgreSQL у кластері (без постійного диска). Вона бере змінні з ConfigMap `django-config` (його створює Argo CD) і Secret `django-secrets`:

```sh
kubectl apply -f - <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: db
  namespace: django
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: db
  template:
    metadata:
      labels:
        app: db
    spec:
      containers:
        - name: postgres
          image: postgres:16
          ports:
            - containerPort: 5432
          envFrom:
            - configMapRef:
                name: django-config
            - secretRef:
                name: django-secrets
          readinessProbe:
            exec:
              command: ["sh", "-c", "pg_isready -U $POSTGRES_USER -d $POSTGRES_DB"]
            initialDelaySeconds: 5
            periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: db
  namespace: django
spec:
  selector:
    app: db
  ports:
    - port: 5432
      targetPort: 5432
YAML

kubectl -n django rollout status deployment/db --timeout=180s
```

Якщо ConfigMap `django-config` ще немає, зачекайте 1-2 хвилини, поки Argo CD синхронізує застосунок, і повторіть.

## 2. Перевірка Jenkins job

```sh
terraform output jenkins_url
eval "$(terraform output -raw jenkins_admin_password_command)"; echo   # пароль admin
```

Через JCasC автоматично створюються креденшел `github-token` і pipeline-job **`django-ci-cd`**. Job бере `lesson-8-9/Jenkinsfile` з гілки `main` і перевіряє репозиторій кожні 2 хвилини.

Агент збірки — тимчасовий pod з контейнерами `kaniko` і `git`, ServiceAccount `jenkins-sa`. Права на push в ECR він отримує через IRSA, без статичних AWS-ключів.

Збірку запускає будь-який ваш коміт у `main`. Наприклад, змініть текст головної сторінки в `django-docker/config/urls.py`, закомітьте в гілку і злийте PR у `main`:

```sh
git add django-docker/config/urls.py
git commit -m "django: update home page"
git push origin lesson-8-9
# GitHub: Pull request lesson-8-9 → main → Merge
```

Протягом ~2 хвилин Jenkins запускає білд. Коміти самого Jenkins (`[skip ci]`) збірку не запускають: такі білди завершуються зі статусом `Skipped: commit from Jenkins`.

Успішний білд: етапи **Build & Push (Kaniko)** і **Update Helm chart** зелені. Результат:

```sh
# новий тег в ECR
aws ecr describe-images --region eu-west-2 --repository-name django-app \
  --query 'sort_by(imageDetails,&imagePushedAt)[-1].imageTags'
```

У GitHub з'являється коміт `ci: django image tag -> v1.0.N-xxxxxxx [skip ci]`.

## 3. Результат в Argo CD

```sh
terraform output argocd_url
eval "$(terraform output -raw argocd_admin_password_command)"; echo   # пароль admin
```

Application `django` стежить за `lesson-8-9/charts/django-app` у гілці `main` (auto-sync, `prune`, `selfHeal`, опитування Git кожні 60 с). Після коміту Jenkins застосунок переходить у **Synced / Healthy** з новим образом:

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
