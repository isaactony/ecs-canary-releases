FROM python:3.13-slim-trixie AS build
WORKDIR /srv
RUN pip install --no-cache-dir uv==0.9.5
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project

FROM python:3.13-slim-trixie
WORKDIR /srv
RUN useradd --system --uid 10001 app
COPY --from=build /srv/.venv .venv
COPY app app
ARG VERSION=local
ENV VERSION=$VERSION PATH=/srv/.venv/bin:$PATH PYTHONUNBUFFERED=1
USER 10001
EXPOSE 8080
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
