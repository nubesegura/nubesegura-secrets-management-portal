# nubesegura-secrets-management-portal

A central web portal, behind single sign-on, to change the value of existing secrets of AWS Secrets Manager in several
accounts, and to read the history of every change. A value can be written, never read back. Authorization is enforced on
the server.

**Status:** under construction. Nothing is deployed.

## Documentation

| Document | Content |
|---|---|
| [Architecture](docs/architecture.md) | Flow, decisions and resource inventory |
| [Runbook](docs/runbook.md) | Deployment, manual steps and recovery |
| [API](docs/openapi.yaml) | The routes, their answers and errors (OpenAPI) |

## Stack

Flutter web, Python 3.14 on AWS Lambda, Amazon API Gateway, Amazon Cognito with IAM Identity Center, AWS KMS, Amazon
DynamoDB, Amazon CloudFront and Amazon S3, defined with AWS SAM.

## Local checks

On Linux, with Python 3.14 and Flutter 3.50.1:

```bash
python3.14 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
bash scripts/ci_local.sh            # every job
bash scripts/ci_local.sh lint       # one job: lint types imports test frontend iac workflows
```

## Branches

Work happens in short `feature/*` branches that merge into `main`, the only branch that is deployed.

This repository is public: it holds no real data.
