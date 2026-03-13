FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# System deps (kept minimal; add build-essential if you hit wheels issues)
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
  && rm -rf /var/lib/apt/lists/*

COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

COPY app /app/app
COPY scripts /app/scripts
COPY data /app/data

EXPOSE 8000

# Azure Container Apps often expects the app to listen on the configured target port.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]

