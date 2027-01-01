# Runbook

Commands use placeholders in angle brackets: replace them, and never paste a real value into this repository, an issue or
a chat. Stacks: `stk-useast2-secretsportal-app-org` (`us-east-2`) and `stk-useast1-secretsportal-edge-org` (`us-east-1`).

## Deploy

1. A merge into `main` runs `deploy`, which only prepares and shows the change sets. It can also be started by hand.
2. Read the summary, above all the rows marked deleted or replaced.
3. Start `apply` on `main` with the plan shown by that run. Change sets and artifacts are usable for 7 days.

Secrets of the environment `infra`: `ROLE_ARN`, `ALERT_EMAIL`, `IDENTITY_STORE_ID`, `INSTANCE_KEY_ARN`, `GROUP_IDS`
(always); `SAML_METADATA_URL` (with `LoginEnabled` true); `DEVELOP_ACCOUNT_ID`, `PRODUCTION_ACCOUNT_ID` (when `Targets`
includes them). What is connected changes only in `parameters/org.json`: emptying a secret disconnects nothing.

### Set a secret

```bash
gh secret set <NAME> --env infra              # type or paste the value at the prompt
gh secret set <NAME> --env infra < <file>     # or give it on standard input
```

Never use `--body`: the value stays in the shell history. Always give `--env infra`: a secret of the repository, without
it, can be read by a workflow of any branch.

### After the first deployment

The logs of this repository are public. For the `deploy` run and the `apply` run, count the lines that look like an
account ID, an Identity Store ID or an email. Only the count is printed:

```bash
gh run view <run id> --log | grep -cE '[0-9]{12}|d-[0-9a-f]{10}|[[:alnum:]._%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}'
```

If it is not 0, read the matching lines on your computer. If one is a private value, delete the logs of that run:
`gh api --method DELETE repos/<owner>/<repository>/actions/runs/<run id>/logs`.

To close the portal at once, remove the assignment in IAM Identity Center (open sessions end within one hour), then set
`Targets` to `none`.

## Confirm the email

Three subscriptions wait for confirmation after the first deployment: attempts and alarms (`us-east-2`) and alarms
(`us-east-1`). They expire within days. Take the token from the link of each message and confirm it signed in, so that
the link of a later message cannot cancel the notices:

```bash
aws sns confirm-subscription --profile <profile> --region <region> --topic-arn <topic ARN> --token <token> \
  --authenticate-on-unsubscribe true
```

`apply` shows only `confirmed` or `pending`, and stops while `Targets` is not `none` and it is pending.

## First creation fails

CloudFormation deletes what it created. The deletion protection of the table and of the user pool, or the policy of the
table, can stop it: the stack stays in `ROLLBACK_FAILED` and `apply` refuses to continue. Everything is empty at this
point. With the break-glass role:

```bash
aws dynamodb delete-resource-policy --profile <break-glass> --region us-east-2 --resource-arn <table ARN>
aws dynamodb update-table --profile <break-glass> --region us-east-2 --table-name <table> --no-deletion-protection-enabled
aws dynamodb delete-table --profile <break-glass> --region us-east-2 --table-name <table>
```

Do the same for a user pool that is left (deactivate its deletion protection in the console, then delete it), delete
the stack and run `deploy` again. A stack in `ROLLBACK_COMPLETE` is only deleted.

## Roll back by hand

- A working change is undone by reverting it in a pull request, then `deploy` and `apply`.
- `UPDATE_ROLLBACK_FAILED`: continue the rollback, then run `deploy` again.

```bash
aws cloudformation continue-update-rollback --profile <profile> --region <region> --stack-name <stack>
```

## Check the files of the site

Compares what the bucket serves with what was built. Download the artifact `deploy-package` of the `deploy` run that
was applied, then:

```bash
aws s3 sync s3://<site bucket> served --profile <profile>
(cd <artifact>/site && find . -type f ! -name config.json -exec sha256sum {} +) > build.sha256
(cd served && sha256sum --check --quiet ../build.sha256)
```

No output means that every built file is served unchanged. Read `served/config.json` by eye: it has only
`login_domain`, `client_id` and `mode`. Files of the previous deployment are also kept in the bucket.

## Change the encryption key

AWS does not rotate asymmetric keys. In a pull request, replace the key of `templates/app.yaml` by a new resource with
another logical ID and point the alias to it. The change set shows the old key as deleted: that is expected, and it
stays recoverable for 30 days. A form opened before the change is rejected and opened again.

## Restored table

The records can be restored to any moment of the last 7 days, always into a new table. The policy of the table denies
the restore to everyone: the break-glass role removes that statement first and puts it back afterwards. The new table
has no resource policy, no automatic deletion, no recovery and no deletion protection. Before anyone uses it, apply the
policy of the original, with the new table name, and turn the other three on. The portal keeps reading the original
table; copying records back into it is a separate, reviewed step.
