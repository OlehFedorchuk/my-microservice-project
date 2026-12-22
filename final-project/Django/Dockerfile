FROM python:3.12-slim

# Python не пише .pyc і одразу виводить логи (видно в kubectl logs)
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

COPY app/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app/ .
RUN python manage.py collectstatic --noinput

# Застосунок працює від непривілейованого користувача, а не від root
RUN useradd --system --uid 10001 --no-create-home app
USER app

EXPOSE 8000

# gunicorn — production WSGI-сервер; статику віддає WhiteNoise
CMD ["gunicorn", "config.wsgi:application", \
     "--bind", "0.0.0.0:8000", \
     "--workers", "2", "--threads", "2", \
     "--access-logfile", "-"]
