# syntax=docker/dockerfile:1
# ---------- build: instala as dependências num virtualenv isolado ----------
FROM python:3.11-slim AS build
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# ---------- runtime: só o venv + código, usuário sem privilégios ----------
FROM python:3.11-slim
ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
RUN useradd --create-home --uid 10001 app
WORKDIR /app

COPY --from=build /opt/venv /opt/venv
COPY --chown=app:app . .
# estado da blockchain (data/state.json): diretório gravável pelo usuário app
RUN mkdir -p /app/data && chown app:app /app/data
VOLUME ["/app/data"]

USER 10001
EXPOSE 5001
CMD ["gunicorn", "--bind", "0.0.0.0:5001", "app:app"]
