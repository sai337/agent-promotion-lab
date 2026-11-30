# agent-base: one hardened base image for agents in every zone (sbx -> staging -> canary -> prod)
# and both runtimes (NVIDIA OpenShell sandboxes, CNCF Agent Substrate actors).
# Contract the runtimes rely on: non-root uid/gid 1500 "agent", writable /sandbox, long-running CMD.
# Pin the base by digest in your registry before prod (platform.yaml enforces digests in prod zones).
ARG PYTHON_IMAGE=python:3.13-slim
FROM ${PYTHON_IMAGE}

LABEL org.opencontainers.image.title="agent-base" \
      org.opencontainers.image.description="Hardened Python agent base: tini, curl, git, jq, uv, LLM + MCP + OpenTelemetry SDKs" \
      org.opencontainers.image.source="https://github.com/sai337/agent-promotion-lab" \
      org.opencontainers.image.licenses="Apache-2.0"

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1 \
    HOME=/home/agent \
    OTEL_SERVICE_NAME=agent \
    OTEL_TRACES_EXPORTER=otlp OTEL_METRICS_EXPORTER=none OTEL_LOGS_EXPORTER=none

# OS tools an agent typically shells out to. No compilers, no package manager caches left behind.
RUN apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && apt-get install -y --no-install-recommends ca-certificates curl git jq tini procps unzip \
 && rm -rf /var/lib/apt/lists/*

# Python toolkit, hash-locked (requirements.txt is generated from requirements.in).
COPY requirements.txt /tmp/requirements.txt
RUN pip install --require-hashes -r /tmp/requirements.txt \
 && rm -f /tmp/requirements.txt \
 && python -c "import anthropic, openai, mcp, httpx, opentelemetry.sdk, yaml; print('toolkit ok')" \
 && python -m pip uninstall -y pip >/dev/null \
 && rm -rf /usr/local/lib/python3*/ensurepip
# pip is removed (with its vendored libraries) after install; agents install extras with uv.

# Non-root agent user and the writable work dirs the runtimes expect.
RUN groupadd --gid 1500 agent \
 && useradd --uid 1500 --gid agent --create-home --shell /usr/sbin/nologin agent \
 && install -d -o agent -g agent /sandbox /app /home/agent/.cache

COPY --chown=root:root agent-info /usr/local/bin/agent-info
RUN chmod 0755 /usr/local/bin/agent-info

WORKDIR /sandbox
USER 1500:1500
# No ENTRYPOINT: sandbox runtimes (OpenShell supervisor, Substrate ateom) own PID 1 and inject their own init.
# On plain Kubernetes, run with: command: ["/usr/bin/tini", "--"]
CMD ["sleep", "infinity"]
