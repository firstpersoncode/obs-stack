# GitOps directory

This directory holds deployment documentation and references for the GitOps pipeline.

Stack definitions live in `deploy/dev/stack.yml` and `deploy/prod/stack.yml`. The deploy workflow (`deploy.yml`) selects the appropriate stack based on the target environment.

Changes under `deploy/`, `config/`, `infra/`, or `.github/workflows/` trigger validation and deployment (see `.github/workflows/validate.yml` and `deploy.yml`).
```