# agent-base image

One base image for every agent, in every zone and both runtimes.

| What | Detail |
|---|---|
| Base | `python:3.13-slim` + `apt-get upgrade` (pin by digest before prod); pip removed after install, use `uv` |
| OS tools | tini, curl, git, jq, procps, unzip, ca-certificates |
| Python toolkit (hash-locked) | anthropic, openai, mcp, httpx, requests, pydantic, pyyaml, tenacity, OpenTelemetry SDK + OTLP/HTTP exporter, uv |
| User | `agent` uid/gid 1500, no login shell, writable `/sandbox` and `/app` |
| Entrypoint | none (the sandbox runtime owns PID 1); `tini` is installed for plain pods; default `sleep infinity` |
| Check | `agent-info` prints user, tools and package versions |

Build on a laptop and load into kind:

```bash
make base-image                 # docker build -t agent-base:dev images/agent-base
make base-image-kind CLUSTER=oslab
```

CI (`.github/workflows/agent-base.yml`) builds it, runs `agent-info`, scans it with Trivy (fails on fixable HIGH/CRITICAL),
writes an SBOM, and on `main` pushes `ghcr.io/sai337/agent-base:<sha>` and `:main`.

Agents build on it:

```dockerfile
FROM ghcr.io/sai337/agent-base:main
COPY --chown=agent:agent advisor.py /app/advisor.py
```

To change the toolkit: edit `requirements.in`, then
`uv pip compile requirements.in --python-version 3.13 --universal --generate-hashes -o requirements.txt`.
