# CI/CD для Django: Jenkins + Helm + Terraform + Argo CD

Продовження ДЗ-7. Terraform, окрім VPC, EKS, ECR і S3-бекенда, тепер встановлює через Helm **Jenkins** і **Argo CD**. Після `git push` образ збирається і розгортається в кластері без ручних кроків.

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
  бачить новий коміт → helm template → застосовує в namespace django
        │
        ▼
EKS: Deployment / Service (LoadBalancer) / ConfigMap / HPA
```

- **Регіон:** `eu-west-2`
- **Кластер:** `django-eks`, 2 вузли `m7i-flex.large` (Free Tier) у приватних підмережах
- **Образ:** ECR `django-app`, теги незмінні (`IMMUTABLE`): кожна збірка Jenkins отримує новий тег

> EKS, вузли EC2, NAT Gateway і три LoadBalancer-и (Jenkins, Argo CD, Django) платні. Після перевірки виконайте розділ «Видалення ресурсів».

## Що змінилось порівняно з ДЗ-7

| Що | Зміна |
| --- | --- |
| `modules/eks` | OIDC-провайдер (IRSA), `aws_ebs_csi_driver.tf` (диск для Jenkins), нові виводи |
| `modules/jenkins` | **новий**: Helm release Jenkins, JCasC, IAM-роль для Kaniko → ECR, StorageClass gp3 |
| `modules/argo_cd` | **новий**: Helm release Argo CD + чарт `charts/` з Application і Repository |
| `main.tf` | провайдери kubernetes/helm, Metrics Server через Terraform, модулі jenkins і argo_cd |
| Вузли | `t3.small` → `m7i-flex.large`: на `t3.small` максимум 11 подів, а потрібно ~25; `t3.medium` недоступний на Free Tier |
| `Jenkinsfile` | **новий**: збірка, push, оновлення чарта |
| `charts/django-app` | без змін, лише коментар про рядки, які оновлює Jenkins |

## Структура

```text
my-microservice-project/          ← один GitHub-репозиторій
├── django-docker/                ← код Django + Dockerfile (контекст збірки Kaniko)
└── lesson-8-9/
    ├── main.tf  backend.tf  outputs.tf  variables.tf
    ├── terraform.tfvars.example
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

Jenkins і Argo CD працюють з одним репозиторієм. Шляхи задаються змінними `app_context_dir`, `jenkinsfile_path` і `chart_path`. Якщо застосунок і чарт лежать у різних репозиторіях, вкажіть різні `app_repo_url` і `charts_repo_url`.

Нескінченного циклу немає: Jenkins комітить із позначкою `[skip ci]`, і збірка, запущена таким комітом, одразу завершується зі статусом `NOT_BUILT`.

## 1. Підготовка

```sh
brew install awscli terraform kubectl helm
aws sts get-caller-identity
```

GitHub → Settings → Developer settings → **Personal access tokens (classic)** → токен зі scope `repo`.

Запуште `django-docker/` і `lesson-8-9/` у гілку `main` репозиторію на GitHub. Jenkins і Argo CD беруть файли саме звідти, а не з диска.

```sh
cd lesson-8-9
cp terraform.tfvars.example terraform.tfvars   # заповніть github_* і URL репозиторію
```

`terraform.tfvars` потрапляє під `*.tfvars` у `.gitignore`, тому токен не буде закомічено.

## 2. Створіть інфраструктуру

Блок `backend "s3"` у `backend.tf` має бути **закоментований**.

```sh
terraform init
terraform fmt -recursive
terraform validate

# Спершу мережа, ECR і кластер: провайдерам kubernetes/helm потрібна адреса кластера
terraform apply -target=module.vpc -target=module.s3_backend -target=module.ecr -target=module.eks

# Потім усе інше: Metrics Server, Jenkins, Argo CD
terraform apply
```

## 3. Перенесіть стан у S3

Розкоментуйте `backend "s3"` у `backend.tf`, потім:

```sh
terraform init -migrate-state
terraform plan
```

## 4. Підключіть kubectl і перевірте компоненти

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl get nodes
kubectl -n jenkins get pods,svc
kubectl -n argocd get pods,svc
kubectl -n argocd get applications
```

## 5. Secret і PostgreSQL для Django

Як і в ДЗ-7, паролі не зберігаються в Git. Argo CD створить namespace `django`, але Secret потрібно створити вручну:

```sh
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" \
  --dry-run=client -o yaml | kubectl apply -f -
```

Тимчасову PostgreSQL запустіть тим самим маніфестом, що в ДЗ-7 (крок 8). Він бере змінні з ConfigMap `django-config`, а той створює Argo CD.

## 6. Jenkins

```sh
terraform output jenkins_url
eval "$(terraform output -raw jenkins_admin_password_command)"; echo   # пароль admin
```

JCasC створює все автоматично:

- креденшел `github-token` (з Kubernetes Secret `github-credentials`);
- глобальні змінні `ECR_REPOSITORY`, `AWS_REGION`, `CHARTS_REPO_URL`, `CHART_VALUES_PATH`, `APP_CONTEXT_DIR`;
- pipeline-job **`django-ci-cd`**: бере `lesson-8-9/Jenkinsfile` з гілки `main` і перевіряє репозиторій кожні 2 хвилини.

Агент запускається як окремий pod з контейнерами `kaniko` і `git`. Він працює під ServiceAccount `jenkins-sa`, який через IRSA отримує IAM-роль з правом push в ECR. Статичні AWS-ключі не потрібні.

Перший запуск: **django-ci-cd → Build Now**.

## 7. Argo CD

```sh
terraform output argocd_url
eval "$(terraform output -raw argocd_admin_password_command)"; echo   # пароль admin
```

Application `django` стежить за `lesson-8-9/charts/django-app` у гілці `main`. Увімкнено `automated` (`prune` + `selfHeal`), `CreateNamespace=true`, Git опитується кожні 60 с. Назва Application є назвою Helm release, тому ресурси називаються як у ДЗ-7: `django`, `django-config`.

## 8. Перевірте весь ланцюжок

1. Змініть щось у `django-docker/` і запуште в `main`.
2. Jenkins → `django-ci-cd`: новий білд, етапи **Build & Push (Kaniko)** і **Update Helm chart** зелені.
3. Новий тег в ECR:
   ```sh
   aws ecr describe-images --region eu-west-2 --repository-name django-app \
     --query 'sort_by(imageDetails,&imagePushedAt)[-1].imageTags'
   ```
4. У GitHub з'явився коміт `ci: django image tag -> v1.0.N-xxxxxxx [skip ci]`.
5. Argo CD UI: `django` у стані **Synced / Healthy**, поди з новим образом:
   ```sh
   kubectl -n django get deploy django -o jsonpath='{.spec.template.spec.containers[0].image}'
   ```
6. `kubectl -n django get svc django` → `http://<EXTERNAL-IP>/admin/`

## Видалення ресурсів

Спершу приберіть усе, що створило LoadBalancer-и, інакше VPC не видалиться:

```sh
kubectl -n argocd delete application django     # Argo CD видалить Deployment/Service/HPA
kubectl delete namespace django
```

Потім закоментуйте `backend "s3"` у `backend.tf` і виконайте:

```sh
terraform init -migrate-state
terraform destroy
```

Terraform видалить Argo CD, Jenkins (разом з їхніми LoadBalancer-ами), Metrics Server, кластер, ECR і VPC. Перевірка:

```sh
aws elb describe-load-balancers --region eu-west-2 --query 'LoadBalancerDescriptions[].LoadBalancerName'
aws eks list-clusters --region eu-west-2
```

## Де що налаштовується

| Що | Де |
| --- | --- |
| Регіон, кластер, вузли, бакет | `main.tf` (`locals`) |
| GitHub-токен, URL і шляхи в репозиторії | `terraform.tfvars` / `variables.tf` |
| Плагіни, креденшели, job Jenkins (JCasC) | `modules/jenkins/values.yaml` |
| IAM-роль Kaniko → ECR | `modules/jenkins/jenkins.tf` |
| Налаштування Argo CD | `modules/argo_cd/values.yaml` |
| Application і Repository | `modules/argo_cd/jenkins.tf` → `modules/argo_cd/charts/` |
| Кроки пайплайна | `Jenkinsfile` |
| Образ, змінні ConfigMap, HPA | `charts/django-app/values.yaml` |

## Відомі проблеми та їх вирішення

| Симптом | Причина | Рішення (вже в коді) |
| --- | --- | --- |
| Node group `CREATE_FAILED`: *instance type is not eligible for Free Tier* | Акаунт на Free Tier, `t3.medium` заборонений | `node_instance_types = ["m7i-flex.large"]` у `main.tf` |
| `jenkins-0` в `Init:CrashLoopBackOff`, у лозі init: *requires a greater version of Jenkins* | Чарт 5.7.15 ставить старий Jenkins 2.479.2, а плагіни найновіші | `controller.image.tag: lts-jdk21` у `modules/jenkins/values.yaml` |
| `jenkins-0` в `CrashLoopBackOff`, у лозі: *DefaultCrumbIssuer : excludeClientIPFromCrumb* | Чарт генерує параметр, якого немає в новому Jenkins | `controller.csrf.defaultCrumbIssuer.enabled: false` |
| `terraform apply`: *cannot re-use a name that is still in use* | У кластері лишився зламаний Helm-реліз | `helm uninstall jenkins -n jenkins`, потім `terraform apply` |

Діагностика Jenkins:

```sh
kubectl -n jenkins get pods
kubectl -n jenkins logs jenkins-0 -c init --tail=60                  # якщо Init:...
kubectl -n jenkins logs jenkins-0 -c jenkins --previous --tail=100   # якщо CrashLoopBackOff
```

> Версії Helm-чартів: Jenkins `5.7.15` (`modules/jenkins/variables.tf`), Argo CD `7.7.11` (`modules/argo_cd/variables.tf`). Перевірте актуальні версії командою `helm search repo jenkins/jenkins --versions` / `helm search repo argo/argo-cd --versions`.
