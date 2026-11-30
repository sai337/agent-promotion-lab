# package-advisor agent image, built on the shared agent-base (images/agent-base).
# Local/kind: BASE=agent-base:dev (make base-image). Registry: BASE=ghcr.io/sai337/agent-base@sha256:...
ARG BASE=agent-base:dev
FROM ${BASE}
COPY --chown=agent:agent advisor.py /app/advisor.py
WORKDIR /sandbox
USER 1500:1500
CMD ["sleep", "infinity"]
