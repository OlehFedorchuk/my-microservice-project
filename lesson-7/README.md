# Django у Kubernetes на AWS

Ця інструкція веде від перевірки AWS до відкриття Django-застосунку в браузері. Усі команди запускайте в Terminal на Mac. Terraform-команди виконуйте з кореневої теки `lesson-7` — тієї, де лежать `main.tf` і `backend.tf`.

## Що створюється

- EKS-кластер `django-eks` із двома початковими вузлами.
- Репозиторій ECR `django-app` для Docker-образу.
- NAT Gateway, Elastic IP і маршрути для виходу приватних підмереж в інтернет.
- S3-бакет і DynamoDB-таблиця для віддаленого стану Terraform.
- Kubernetes Deployment, ConfigMap, Service типу `LoadBalancer` і HPA для Django.

Terraform використовує вже наявну VPC `Project-vpc` і її підмережі. Цей проєкт не створює та не видаляє саму VPC. PostgreSQL-чарт не входить до проєкту: нижче наведено тимчасовий спосіб запустити PostgreSQL без окремого сервісу.

> EKS, вузли EC2 і NAT Gateway платні. Щоб припинити нарахування, наприкінці виконайте крок «Видалення ресурсів».

## 1. Підготуйте інструменти й AWS

Потрібні AWS CLI, Terraform, Docker Desktop, `kubectl` і Helm. Якщо користуєтеся Homebrew, встановіть CLI-інструменти так:

```sh
brew install awscli terraform kubectl helm
brew install --cask docker
```

Запустіть Docker Desktop і дочекайтеся, поки він завершить запуск. Переконайтеся, що Docker працює:

```sh
docker info
```

Налаштуйте AWS CLI способом, який наданий для вашого акаунта. Для профілю з access key можна виконати:

```sh
aws configure
```

Перевірте, що CLI увійшов у потрібний акаунт:

```sh
aws sts get-caller-identity
aws configure get region
```

Регіон цього проєкту — `eu-west-2` (Лондон). Облікові дані AWS мають дозволяти створювати EKS, ECR, IAM, EC2, S3 і DynamoDB ресурси.

Переконайтеся, що у вашому акаунті в `eu-west-2` існує потрібна VPC і підмережі:

```sh
aws ec2 describe-vpcs \
  --region eu-west-2 \
  --filters Name=tag:Name,Values=Project-vpc \
  --query 'Vpcs[].{VpcId:VpcId,CIDR:CidrBlock}'

aws ec2 describe-subnets \
  --region eu-west-2 \
  --filters Name=vpc-id,Values="$(aws ec2 describe-vpcs --region eu-west-2 --filters Name=tag:Name,Values=Project-vpc --query 'Vpcs[0].VpcId' --output text)" \
  --query 'Subnets[].{SubnetId:SubnetId,Name:Tags[?Key==`Name`]|[0].Value,AZ:AvailabilityZone}'
```

У цій VPC мають бути приватні підмережі з тегом `Name`, що починається на `Project-subnet-private`, і публічна підмережа з тегом, що починається на `Project-subnet-public`. Саме за цими тегами Terraform їх знаходить. Якщо назви у вашій VPC інші, виправте фільтри в `main.tf`.

## 2. Підготуйте Terraform і назву S3-бакета

Перейдіть у теку проєкту:

```sh
cd "$HOME/Documents/GitHabNeovesrity/DevOpsCICD/my-microservice-project/lesson-7"
```

Дізнайтеся номер AWS-акаунта:

```sh
aws sts get-caller-identity --query Account --output text
```

У `main.tf` знайдіть `terraform_state_bucket` і задайте унікальну назву S3-бакета. Наприклад, якщо номер акаунта `123456789012`, використайте `terraform-state-123456789012-lesson-7`. Назва бакета має бути унікальна серед усіх бакетів AWS. Якщо використовуєте надану назву, залиште її як є.

Перевірте, що блок `backend "s3"` у `backend.tf` поки закоментований. У наданому файлі він уже закоментований. Це потрібно, щоб спочатку Terraform створив бакет для стану.

Ініціалізуйте Terraform, перевірте конфігурацію та подивіться, що буде створено:

```sh
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

Створіть ресурси:

```sh
terraform apply
```

Terraform покаже план і запитає підтвердження. Введіть `yes`. Дочекайтеся завершення: створення EKS-кластера та вузлів може тривати кілька хвилин.

## 3. Перенесіть стан Terraform у S3

Після попереднього кроку бакет і DynamoDB-таблиця вже існують. Відкрийте `backend.tf` і розкоментуйте весь перший блок `terraform { backend "s3" { ... } }`. Перевірте, що `bucket` збігається з назвою, яку вказали в `main.tf`.

Перенесіть локальний стан у S3:

```sh
terraform init -migrate-state
```

Якщо Terraform запитає, чи копіювати стан, підтвердьте перенесення. Переконайтеся, що конфігурація досі актуальна:

```sh
terraform plan
```

Очікувано: Terraform повідомить, що змін немає.

## 4. Під'єднайте `kubectl` до EKS

Додайте новий кластер до локальної конфігурації `kubectl` і перевірте вузли:

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl get nodes
```

Зачекайте, доки вузли матимуть статус `Ready`.

## 5. Зберіть Django-образ і завантажте його в ECR

Вкажіть шлях до теки з Django Dockerfile з попереднього завдання. Наприклад:

```sh
DJANGO_DIR="$HOME/Documents/GitHabNeovesrity/DevOpsCICD/my-microservice-project/django-docker"
```

Переконайтеся, що за цим шляхом є `Dockerfile`, а застосунок запускається локально. Не додавайте `.env` із паролями або ключами до Docker-образу: якщо в теці немає `.dockerignore`, створіть його й додайте щонайменше `.env*` та `.git`.

Виконайте в кореневій теці `lesson-7`:

```sh
REGION=eu-west-2
TAG=v1
ECR_URL="$(terraform output -raw ecr_repository_url)"
REGISTRY_HOST="${ECR_URL%%/*}"

aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "$REGISTRY_HOST"

tar --exclude='.env*' --exclude='.git' -C "$DJANGO_DIR" -cf - . \
  | docker build --platform linux/amd64 -t "$ECR_URL:$TAG" -

docker push "$ECR_URL:$TAG"
```

Перевірте, що образ завантажився:

```sh
aws ecr describe-images \
  --region eu-west-2 \
  --repository-name django-app \
  --query 'imageDetails[].imageTags[]'
```

У результаті має бути тег `v1`.

## 6. Налаштуйте змінні ConfigMap і секрети

Відкрийте `charts/django-app/values.yaml`. У секції `env` перевірте значення, перенесені з попереднього завдання: `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_HOST`, `POSTGRES_PORT`, `DEBUG` і `ALLOWED_HOSTS`. Змініть їх, якщо вони відрізняються від вашого Django-проєкту.

ConfigMap не призначений для паролів і приватних ключів. Створіть файл `~/django-secrets.env` поза проєктом із такими рядками, замінивши приклади на власні значення:

```text
DJANGO_SECRET_KEY=замініть-на-довгий-випадковий-ключ
POSTGRES_PASSWORD=замініть-на-надійний-пароль
```

Обмежте доступ до файлу й створіть Kubernetes Secret:

```sh
chmod 600 "$HOME/django-secrets.env"
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" \
  --dry-run=client -o yaml | kubectl apply -f -
```

Deployment підключає `django-config` і Secret `django-secrets` до контейнера через `envFrom`.

### Запустіть PostgreSQL у кластері

Створіть тимчасовий PostgreSQL Deployment і внутрішній Service `db`:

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

## 7. Встановіть Metrics Server і Django через Helm

HPA потребує Metrics Server для читання CPU-метрик. Встановіть його один раз у кластер:

```sh
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
helm repo update
helm upgrade --install metrics-server metrics-server/metrics-server \
  --namespace kube-system
```

Встановіть Django-чарт. Команда підставляє адресу ECR, створену Terraform:

```sh
helm upgrade --install django ./charts/django-app \
  --namespace django \
  --set image.repository="$(terraform output -raw ecr_repository_url)"
```

Перевірте запуск:

```sh
kubectl -n django get pods,svc,hpa
kubectl -n django rollout status deployment/django --timeout=300s
```

Усі Django-поди мають стати `Ready`. Дочекайтеся зовнішньої адреси LoadBalancer:

```sh
kubectl -n django get service django --watch
```

Коли в колонці `EXTERNAL-IP` з'явиться DNS-адреса, зупиніть стеження клавішами `Ctrl+C` і відкрийте `http://<EXTERNAL-IP>/` у браузері. Адмінка доступна за адресою `http://<EXTERNAL-IP>/admin/`.

Після запуску бази й Django застосуйте міграції та створіть адміністратора:

```sh
kubectl -n django exec deployment/django -- python manage.py migrate
kubectl -n django exec -it deployment/django -- python manage.py createsuperuser
```

Перевірте HPA й метрики:

```sh
kubectl -n django get hpa
kubectl -n django top pods
```

HPA налаштований на CPU 70%, мінімум 2 і максимум 6 Django-подів. Якщо CPU відображається як `<unknown>`, перевірте Metrics Server:

```sh
kubectl -n kube-system get deployment metrics-server
kubectl get apiservice v1beta1.metrics.k8s.io
```

## Де шукати налаштування

- `main.tf` — регіон, назви VPC, кластеру, бакета, тип і кількість вузлів.
- `modules/eks/` — кластер EKS, його IAM-ролі та група вузлів.
- `modules/ecr/` — Docker-реєстр ECR.
- `modules/s3-backend/` — бакет S3 і таблиця DynamoDB для стану Terraform.
- `modules/vpc/` — модуль VPC із попереднього завдання; у цьому розгортанні він не створює VPC, бо використовується наявна `Project-vpc`.
- `charts/django-app/values.yaml` — Docker-образ, порт, змінні ConfigMap та параметри HPA.
- `charts/django-app/templates/` — Kubernetes Deployment, Service, ConfigMap і HPA.

## Видалення ресурсів

Щоб припинити нарахування за застосунок і AWS-ресурси уроку, спершу видаліть Helm-реліз та базу:

```sh
helm uninstall django --namespace django
kubectl delete namespace django
helm uninstall metrics-server --namespace kube-system
```

Terraform не може видалити S3-бакет, поки він використовується як бекенд свого стану. Відкрийте `backend.tf` і знову закоментуйте весь блок `terraform { backend "s3" { ... } }`. Потім поверніть стан із S3 локально:

```sh
terraform init -migrate-state
```

Підтвердьте копіювання стану, якщо Terraform запитає. Після міграції видаліть створені ресурси:

```sh
terraform destroy
```

Введіть `yes` після перевірки плану. Налаштування Terraform видаляє також Docker-образи з ECR і версії об'єктів у S3-бакеті стану. Сама VPC і її підмережі залишаться.

Після видалення перевірте, що стан порожній і кластер більше не існує:

```sh
terraform state list
aws eks list-clusters --region eu-west-2
```
