FROM python:3.12-slim AS runtime
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 TZ=Asia/Shanghai
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --retries 5 -r requirements.txt
EXPOSE 8080 8443
USER 10001:10001
HEALTHCHECK --interval=15s --timeout=5s --start-period=15s --retries=3 \
  CMD python -c "from urllib.request import urlopen; urlopen('http://127.0.0.1:8080/api/v1/health', timeout=4)"
CMD ["python", "-m", "api.serve"]

FROM runtime AS tests
USER root
COPY requirements-test.txt .
RUN pip install --no-cache-dir -r requirements-test.txt
COPY api/ api/
COPY tests/ tests/
USER 10001:10001
CMD ["python", "-m", "pytest", "-p", "no:cacheprovider", "-q"]

FROM runtime AS production
COPY api/ api/
