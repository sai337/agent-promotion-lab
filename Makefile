# Laptop / sbx-cluster entry points. Each wraps a script that CI also runs.
CLUSTER ?= oslab
.PHONY: base-image base-image-kind sbx-promote sbx-down zone-smoke phase0 help
help:               ## list targets
	@grep -E '^[a-z0-9-]+:.*##' $(MAKEFILE_LIST) | sed 's/:.*##/ -/'
base-image:         ## build the shared agent base image (agent-base:dev) and print its contents
	docker build -t agent-base:dev images/agent-base
	docker run --rm agent-base:dev agent-info
base-image-kind: base-image ## load agent-base:dev into the kind cluster $(CLUSTER)
	kind load docker-image agent-base:dev --name $(CLUSTER)
sbx-promote:        ## full POC on kind: OpenShell platform, 18-case suite, agent sbx -> staging -> canary -> prod
	bash e2e/promote-kind.sh
sbx-down:           ## delete the kind cluster
	kind delete cluster --name $(CLUSTER)
zone-smoke:         ## sbx-zone chart guardrail checks Z1-Z8 on the current cluster (needs an enforcing CNI)
	bash e2e/zone-smoke.sh
phase0:             ## Kiro Phase 0 end to end with a report in docs/runs/ (see docs/KIRO-CONTEXT.md)
	bash scripts/phase0.sh
