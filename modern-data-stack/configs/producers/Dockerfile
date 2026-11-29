FROM python:3.12-slim

RUN pip install --no-cache-dir kafka-python psycopg2-binary

WORKDIR /app
COPY pos_producer.py app_producer.py ./

CMD ["python", "pos_producer.py"]
