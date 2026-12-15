# Django, PostgreSQL і Nginx у Docker

Навчальний вебзастосунок, побудований на Django з PostgreSQL як базою даних і Nginx як зворотним проксі. Docker Compose керує запуском і взаємодією сервісів.

## Архітектура

- **Django (`web`)** — обробляє запити застосунку.
- **PostgreSQL (`db`)** — зберігає дані.
- **Nginx (`nginx`)** — приймає HTTP-запити та передає їх Django.

## Вимоги

- Docker
- Docker Compose

## Запуск

У корені проєкту виконайте:

```bash
docker-compose up -d --build
```
