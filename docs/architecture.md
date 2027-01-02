# Architecture - Secrets Management Portal

> **Status:** sign-in and the two practice secrets are deployed. The register of renewals (S5) is not deployed yet.

A website with single sign-on where `SecOps` updates the value of existing secrets of AWS Secrets Manager in the Develop and Production accounts, and `Auditor` reads who changed what, when and why. No value is ever shown.

The diagrams are added when the first version is deployed and verified. The inventory below is the valid list.

## How it works

1. The person signs in with IAM Identity Center. Cognito proves who they are; the functions read their groups live.
2. `SecOps` chooses an account and an enabled secret, and writes text, a JSON or one key.
3. The browser encrypts the value with a one-time AES key, and that key with an RSA public key. The private half never leaves AWS KMS.
4. The change function records the attempt, decrypts in memory, enters the account with one role and stores a new version. The version becomes the current one only if nobody changed the secret since the form was opened.
5. It completes the record and sends an email without the value.
6. `Auditor` and `SecOps` search the records for one year.
7. `SecOps` registers when a secret is due to be renewed; `Auditor` reads the register. An edit writes the entry and its record in one transaction.

## Resource inventory

Names follow `<acronym>-<region>-secretsportal[-<descriptor>]-org`. There is one environment, `org`. `<account-id>` is resolved at deployment and never written here. What is connected is decided by two public switches of `parameters/org.json`: `LoginEnabled` and `Targets`. Every resource that admits tags has `team-owner`, `project-name`, `repo-name`, `app-name` and `env-type`.

**When:** 1A closed portal, 1B login, S2 practice secrets, S3 history, S4 real accounts, S5 register, OA own address.

### Stack `stk-useast2-secretsportal-app-org` (Security account, us-east-2)

| Resource | Type | Name | Key settings | When |
|---|---|---|---|---|
| Site bucket and policy | `AWS::S3::Bucket`, `BucketPolicy` | `bckt-useast2-secretsportal-site-<account-id>-org` | Private, SSE-S3, versioning, lifecycle, TLS required; writes only by the deploy role, break-glass and root | 1A |
| Origin access control | `AWS::CloudFront::OriginAccessControl` | `oac-useast2-secretsportal-site-org` | Always signs | 1A |
| Distribution | `AWS::CloudFront::Distribution` | `cfd-useast2-secretsportal-org` (tag `Name`) | HTTPS, `PriceClass_100`, country block, `/api/*` without cache | 1A |
| API guard | `AWS::CloudFront::Function` | `cff-useast2-secretsportal-guard-org` | Six paths and their methods (two on `/api/renewals`), body of 100,000 bytes at most | 1A, S5 |
| Response headers | `AWS::CloudFront::ResponseHeadersPolicy` | `rhp-useast2-secretsportal-org` | CSP, HSTS, no framing | 1A |
| User pool | `AWS::Cognito::UserPool` | `cgnp-useast2-secretsportal-org` | Lite, no registration, deletion protection, `RetainExceptOnCreate` | 1A |
| Login domain | `AWS::Cognito::UserPoolDomain` | Prefix, set as a parameter | Hosted login | 1A |
| SAML provider | `AWS::Cognito::UserPoolIdentityProvider` | `IdentityCenter` | Metadata address from a `NoEcho` parameter | 1B |
| App client | `AWS::Cognito::UserPoolClient` | `cgnc-useast2-secretsportal-org` | Public, code with PKCE, one provider, tokens of 5 minutes, refresh 60 | 1B |
| API, stage, authorizer | `AWS::ApiGatewayV2::Api`, `Stage`, `Authorizer` | `apig-useast2-secretsportal-org`, `$default`, `apiga-useast2-secretsportal-org` | HTTP API, JWT on every route, 5 requests/s and peaks of 5; changes and edits of the register each 1/s and peaks of 2; access log without query | 1A, S5 |
| Routes and integrations | `AWS::ApiGatewayV2::Route`, `Integration` | `GET /api/session`, `/api/secrets`, `/api/secret`, `/api/history`, `/api/renewals`; `POST /api/changes`, `/api/renewals` | `change` serves secrets, changes and edits of the register; `history` serves session, history and the register | 1A, S5 |
| Change function | `AWS::Serverless::Function` | `fnc-useast2-secretsportal-change-org` | Python 3.14, arm64, 28 s, 512 MB (to measure) | 1A |
| History function | `AWS::Serverless::Function` | `fnc-useast2-secretsportal-history-org` | Python 3.14, arm64, 10 s, 256 MB (to measure) | 1A |
| Invocation policies | `AWS::Lambda::ResourcePolicy` | - | Only the API routes of each function; any other invocation denied | 1A, S5 |
| Function roles | `AWS::IAM::Role` | `iamr-useast2-secretsportal-{change,history}-org` | One per function, permissions boundary. On the register, `change` reads and writes one entry and `history` only scans. `change` is never renamed or recreated | 1A, S5 |
| Encryption key | `AWS::KMS::Key`, `Alias` | `alias/kms-useast2-secretsportal-org` | RSA_3072, encrypt and decrypt, only `change` decrypts, 30-day window | 1A |
| Records table | `AWS::DynamoDB::Table` | `tb-useast2-secretsportal-records-org` | On demand, index `by-month`, automatic deletion after 1 year, recovery of 7 days, KMS encryption with the AWS key, deletion protection, `RetainExceptOnCreate`, resource policy, Contributor Insights for throttled keys | 1A |
| Register table | `AWS::DynamoDB::Table` | `tb-useast2-secretsportal-renewals-org` | Keys `account` and `secret`, on demand, no index, no automatic deletion, recovery of 35 days, KMS encryption with the AWS key, deletion protection, `RetainExceptOnCreate`, resource policy, Contributor Insights for throttled keys | S5 |
| Topic of attempts | `AWS::SNS::Topic`, `TopicPolicy`, `Subscription` | `sns-useast2-secretsportal-attempts-org` | Encrypted, TLS required, email from a `NoEcho` parameter | 1A |
| Topic of alarms | `AWS::SNS::Topic`, `TopicPolicy`, `Subscription` | `sns-useast2-secretsportal-alerts-org` | TLS required, same email | 1A |
| Log groups | `AWS::Logs::LogGroup` | `/aws/lambda/fnc-useast2-secretsportal-{change,history}-org`, `/aws/apigateway/apig-useast2-secretsportal-org` | 90 days | 1A |
| Alarms | `AWS::CloudWatch::Alarm`, `AWS::Logs::MetricFilter` | `alrm-useast2-secretsportal-{change-problem,notice-delivery}-org` | Email through the topic of alarms | 1A |
| Budget | `AWS::Budgets::Budget` | `bdg-useast2-secretsportal-org` | USD 10 a month, notices at 80 % and 100 % | 1A |
| Practice secrets | `AWS::SecretsManager::Secret`, `ResourcePolicy` | `sm-useast2-secretsportal-practice-{text,json}-org` | `GenerateSecretString`, tag `secrets-portal` = `enabled`, TLS required | S2, removed in S4 |
| Practice role | `AWS::IAM::Role` | `iamr-useast2-secretsportal-practice-org` | Same trust (two statements) and permissions as the role of a real account, only on the two practice secrets | S2, removed in S4 |
| API certificate, domain, mapping, two alarms | `AWS::CertificateManager::Certificate`, `AWS::ApiGatewayV2::DomainName`, `ApiMapping`, `AWS::CloudWatch::Alarm` | `acm-useast2-secretsportal-api-org`, `api.<site domain>`, `alrm-useast2-secretsportal-api-cert-{30,7}-org` | TLS 1.2, DNS validation | OA |

### Stack `stk-useast1-secretsportal-edge-org` (Security account, us-east-1)

| Resource | Type | Name | Key settings | When |
|---|---|---|---|---|
| CloudFront log | `AWS::Logs::LogGroup`, `DeliverySource`, `DeliveryDestination`, `Delivery` | `/aws/vendedlogs/cloudfront/secretsportal-org`, `secretsportal-cloudfront-org` | 90 days, without the query of the address | 1A |
| Alarm of downloads | `AWS::CloudWatch::Alarm` | `alrm-useast1-secretsportal-downloads-org` | Bytes of CloudFront in 24 hours above `DownloadThresholdBytes` of `parameters/org.json` | 1A |
| Topic of alarms | `AWS::SNS::Topic`, `TopicPolicy`, `Subscription` | `sns-useast1-secretsportal-alerts-org` | TLS required, email from a `NoEcho` parameter | 1A |
| Site certificate and two alarms | `AWS::CertificateManager::Certificate`, `AWS::CloudWatch::Alarm` | `acm-useast1-secretsportal-site-org`, `alrm-useast1-secretsportal-site-cert-{30,7}-org` | DNS validation | OA |

### Used, not created here

| Resource | Owner |
|---|---|
| Deploy role, OIDC provider, permissions boundary, artifacts bucket | `nubesegura-accounts-baseline` |
| Role `iamr-useast2-accounts-secretswriter-org` in Develop and Production | `nubesegura-accounts-baseline` |
| Identity Center instance, users and groups | `nubesegura-aws-identity-center` |
| SAML application of the portal | Manual step in the console of Identity Center |
| `secrets.nube-segura.com`, its API name and validation records | `nubesegura-aws-dns` |
| The secrets and their enabling tag | The team that owns each secret |

## Data

| Data | Class | Where | Kept |
|---|---|---|---|
| Value of a secret | Restricted | Only in Secrets Manager, in its account | Decided by its owner |
| Record of each attempt, with the name of the person | Confidential, personal data | Records table | 1 year, plus 7 days in the recovery copies |
| Register of renewals: names of secrets, dates and who edited | Confidential, personal data | Register table | Until removed, plus 35 days in the recovery copies |
| Operation logs: opaque identifier and client IP address | Internal, personal data | CloudWatch Logs | 90 days |
| Email of each attempt | Confidential | Mailbox of the owner | Decided by its owner |
