FROM python:3.12-slim
WORKDIR /app
COPY backend/requirements.txt /app/backend/requirements.txt
RUN pip install --no-cache-dir -r backend/requirements.txt && useradd --create-home app && mkdir /data && chown app /data
COPY backend /app/backend
USER app
ENV MEXICO_DB=/data/community.sqlite3
EXPOSE 8080
CMD ["sh", "-c", "python -m backend.init_db && exec gunicorn --bind 0.0.0.0:8080 --workers 2 --threads 4 --timeout 60 backend.server:application"]
