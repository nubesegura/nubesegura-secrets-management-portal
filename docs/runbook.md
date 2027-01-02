# Runbook

Commands use placeholders in angle brackets: replace them, and never paste a real value into this repository, an issue or
a chat. Stacks: `stk-useast2-secretsportal-app-org` (`us-east-2`) and `stk-useast1-secretsportal-edge-org` (`us-east-1`).

## Deploy

1. A merge into `main` runs `deploy`, which only prepares and shows the change sets. It can also be started by hand.
2. Read the summary, above all the rows marked deleted or replaced.
3. Start `apply` on `main` with the plan shown by that run. Change sets and artifacts are usable for 7 days.
   `apply` stops, with nothing executed, if the code in the artifacts bucket is no longer that of the plan: run `deploy`
   again and find out who wrote to the bucket. `deploy` stops the same way if the template of its change set is not
   the one that it packaged.

The policies of the records table, of the register table and of the topic of attempts reserve their management to the
deploy role, break-glass and root. A stack operation from the console or your computer that touches them (rollback, deletion) needs one of the
last two; an administrator role is refused.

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

To close the portal at once:

1. In IAM Identity Center, remove the person from the group of the portal, or disable the user.
2. Set `Targets` to `none`, then `deploy` and `apply`.

## Connect the accounts

`Targets` of `parameters/org.json` says which accounts the portal reaches:

| Value | Accounts | Private values it needs |
|---|---|---|
| `none` | None | None |
| `practice` | Two example secrets of the account of the portal | None |
| `develop` | Develop | `DEVELOP_ACCOUNT_ID` |
| `develop-and-production` | Develop and Production | `DEVELOP_ACCOUNT_ID`, `PRODUCTION_ACCOUNT_ID` |

Order:

1. Deploy the portal with `Targets` `none` or `practice`, so that the role of its change function exists.
2. Required before any real account: the permissions boundary that the accounts baseline sets in the account of the
   portal allows it to assume roles inside the organization. Without it the accounts are shown as not available.
3. In the account to connect, the accounts baseline creates `iamr-useast2-accounts-secretswriter-org`, which trusts
   that role of the portal. Without it the account is shown as not available.
4. Set `DEVELOP_ACCOUNT_ID`, change `Targets` to `develop` in a pull request into `main`, then `deploy` and `apply`.
   Coming from `practice`, the plan marks 5 resources as deleted: the 2 practice secrets, their 2 resource policies and
   the practice role. None of them is a table, key or user pool.
5. Change one test secret of Develop. Check its record and its email.
6. Only then: the same baseline role in Production, `PRODUCTION_ACCOUNT_ID` and `develop-and-production`.

To undo a step, put the previous value back, then `deploy` and `apply`. To go back to `none`, the same with `none`: the
portal loses the roles of the accounts, and the secrets, their tags and the history stay as they are. Deleting a secret
of the environment `infra` disconnects nothing. Going back to `practice` creates the two example secrets again.
From `practice` to `none`, the plan marks the same 5 resources of step 4 as deleted: that is expected.

Turning `practice` on, the plan adds 5 resources and modifies the change role, both functions and what reads their ARNs
(key, integrations, function policies). The 2 function policies can show **MAY BE REPLACED**, because CloudFormation
cannot tell in advance that the ARN of a function stays the same. When it is turned on, a row marked **REPLACED** or **DELETED** means stop.
After `apply`, list the secrets as SecOps: it is the first real use of the trust of the practice role. If the account is
not available, read the error of the `AssumeRole` event in CloudTrail, which usually names the kind of policy that
refused (trust policy or permissions boundary).

Before leaving `practice`, prove two changes at the same time:

1. Run `scripts/live_check.py` and confirm. It replaces the content of the two practice secrets and sends about 84
   emails. It never reports the race as proved.
2. Wait 2 minutes and run the two read-only count commands that it prints, one per secret.
3. Each count must be 10 or more. With less the race is not proved: run it again, and connect no real account.

When the step from `practice` to a real account stops:

| What `apply` or the console shows | What to do |
|---|---|
| Change set prepared, not executed | Execute it, or run `deploy` again |
| Stack still updating | Wait: CloudFormation finishes the deletions |
| `UPDATE_ROLLBACK_COMPLETE` | The practice mode is back: fix and run `deploy` again |
| `UPDATE_ROLLBACK_FAILED` | Continue the rollback by hand, then run `deploy` again |
| Stack complete, with a failed deletion of a practice secret | Delete the leftover secret |

## Remove the portal

Do these in order. Emptying the bucket needs the break-glass role, and so do the table and the user pool.

1. Set `Targets` to `none`, then `deploy` and `apply`. Copy the records first if they are needed.
2. The accounts baseline removes its role from each account.
3. With an own address, ask `nubesegura-aws-dns` to remove its aliases.
4. Turn off the termination protection of both stacks, and the deletion protection where it blocks the deletion.
5. Empty the bucket of the site, all versions included.
6. Delete the application stack first, with the break-glass role (for the topic of attempts), then the edge stack: the
   distribution uses the site certificate. The two tables and
   the user pool are retained, and the key waits 30 days. Repeat a deletion that fails.
7. Open the policy of each table and delete them and the user pool. The records and the register are lost.
8. Once the certificates are deleted, ask for the removal of the validation records.

## Own address

`AddressStage` of `parameters/org.json` moves the portal from the AWS address to `secrets.nube-segura.com`
(`<site>`); its API is `api.secrets.nube-segura.com` (`<api>`). Each change is one word in a pull request into `main`,
then `deploy` and `apply`.

Stop, and do not `apply`, if a plan shows the user pool, login domain, identity provider, client, distribution, API,
records table or register table as replaced, may be replaced or deleted.

| Stage | `<site>` on CloudFront | API origin | `execute-api` | Sign-in works on |
|---|---|---|---|---|
| `none` | No | `execute-api` | Open | AWS address |
| `prepare` | No | `execute-api` | Open | AWS address |
| `both` | Yes, with its certificate | `<api>` | Open | AWS address and `<site>` |
| `own` | Yes | `<api>` | Closed | `<site>` only |

**Never skip a step**, in either direction: the API can change before CloudFront does, which cuts `/api/*`.

The records of `<site>` and `<api>` belong to the repository `nubesegura-aws-dns`: ask for them there.

1. Request one temporary public certificate for `<site>` and `<api>` in `us-east-2` (DNS validation, RSA 2048), only to
   read its two validation records.
2. First DNS request: the two validation CNAMEs. Go on only when that certificate is issued: `apply` waits for the
   certificates and runs out of time without the records.
3. Deploy with `prepare`: both certificates, the domain of the API and their alarms.
4. Second DNS request: `<site>` A and AAAA to the distribution (output `DistributionDomainName`) and `<api>` A to the
   regional domain of the API in `us-east-2` (output `ApiRegionalDomainName`), both outputs of the application stack.
   When `https://<api>/api/session` answers 401, delete the temporary certificate.
5. Deploy with `both`. Sign in and out on `https://<site>/` and read the views.
6. Change the start URL of the application in IAM Identity Center and sign in from its tile.
7. Close the tabs still open at the AWS address, then deploy with `own`.

If `apply` runs out of time while a certificate waits for its validation, the stack update goes on. Publish the
validation records, wait for the stack to finish, then run `deploy` and `apply` again. If it cannot finish, cancel the
stack update in CloudFormation, publish the records and repeat from `deploy`.

The way back is the previous word, step by step; from step 6 on, put the start URL back first. To go from `prepare` to
`none`, first ask `nubesegura-aws-dns` to remove the aliases, and keep the validation CNAMEs until the certificates are
deleted. While the certificates exist, never remove those CNAMEs: the renewal needs them. After `own`, the AWS address
still loads the page, without data, and its sign-in fails.

## Confirm the email

Three subscriptions wait for confirmation after the first deployment: attempts and alarms (`us-east-2`) and alarms
(`us-east-1`). They expire within days; asking again for the confirmation of the attempts needs break-glass or root. Take the token from the link of each message and confirm it signed in, so that
the link of a later message cannot cancel the notices:

```bash
aws sns confirm-subscription --profile <profile> --region <region> --topic-arn <topic ARN> --token <token> \
  --authenticate-on-unsubscribe true
```

`apply` shows only `confirmed` or `pending`, and stops while `Targets` is not `none` and it is pending.

## First creation fails

CloudFormation deletes what it created. The deletion protection of the tables and of the user pool, or the policies of the
tables, can stop it: the stack stays in `ROLLBACK_FAILED` and `apply` refuses to continue. Everything is empty at this
point. With the break-glass role, for each table that is left:

```bash
aws dynamodb delete-resource-policy --profile <break-glass> --region us-east-2 --resource-arn <table ARN>
aws dynamodb update-table --profile <break-glass> --region us-east-2 --table-name <table> --no-deletion-protection-enabled
aws dynamodb delete-table --profile <break-glass> --region us-east-2 --table-name <table>
```

Do the same for a user pool that is left (deactivate its deletion protection in the console, then delete it), delete
the stack and run `deploy` again. A stack in `ROLLBACK_COMPLETE` is only deleted.

A failed **update** that created the register table goes back to the previous version, `UPDATE_ROLLBACK_COMPLETE`, and
can leave the table: the next plan then fails because the name exists. Do not delete the stack. With the break-glass
role, check that the table is empty (`Count` is 0), delete it with the three commands above and run `deploy` again.

```bash
aws dynamodb scan --profile <break-glass> --region us-east-2 --table-name tb-useast2-secretsportal-renewals-org \
  --select COUNT
```

## Roll back by hand

- A working change is undone by reverting it in a pull request, then `deploy` and `apply`.
- `UPDATE_ROLLBACK_FAILED`: continue the rollback, then run `deploy` again. `apply` refuses until then.
- Stack updated but the site not published (`apply` fails after its change sets): the new server serves the old page,
  which works. Run `deploy` again and `apply` the new plan.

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
has no resource policy, no automatic deletion, no recovery and no deletion protection. Before anyone uses it, with the
break-glass role, turn the last three on and then apply the policy of the original, with the new table name (once it is
applied, only break-glass, root and the deploy role can change those settings). The portal keeps reading the original
table; copying records back into it is a separate, reviewed step.

### Restored register

The register (`tb-useast2-secretsportal-renewals-org`) can be restored to any moment of the last 35 days, always into a
new table. Its policy denies the restore to everyone and the writes to everyone but the change function. With the
break-glass role, in one sitting:

1. Save the policy of the template, and make a copy to edit:

   ```bash
   aws dynamodb get-resource-policy --profile <break-glass> --region us-east-2 --resource-arn <table ARN> \
     --query Policy --output text > policy.json
   cp policy.json open.json
   ```

2. In `open.json`, remove `dynamodb:RestoreTableToPointInTime` from `DenyCopiesAndDeletion`, and add the break-glass
   role to the exceptions of `DenyWriteOfAnEntry`. Apply it:

   ```bash
   aws dynamodb put-resource-policy --profile <break-glass> --region us-east-2 --resource-arn <table ARN> \
     --policy file://open.json
   ```

3. Restore into a new table (`aws dynamodb restore-table-to-point-in-time`). The new table has no resource policy,
   recovery or deletion protection: it is only the source of the copy. Compare it and copy back, one by one, only the
   entries that are damaged (`get-item`, `put-item`).
4. Delete the restored table.
5. **Last step, never skipped:** put the policy of the template back, and check that nothing differs. A later
   deployment may not close it.

   ```bash
   aws dynamodb put-resource-policy --profile <break-glass> --region us-east-2 --resource-arn <table ARN> \
     --policy file://policy.json
   aws dynamodb get-resource-policy --profile <break-glass> --region us-east-2 --resource-arn <table ARN> \
     --query Policy --output text | diff - policy.json
   ```

## Go back from the register

A pull request reverts `src/`, its tests and `docs/openapi.yaml`, and **keeps `templates/`, with the register table**.
If a plan shows that table as deleted, do not `apply` it.

The old page then shows the edits of the register in the history as attempts of an unknown kind.

If such a plan was executed anyway, the table stays in AWS, outside the stack, and the next plan that creates it fails
because the name exists. Before the new version returns, the break-glass role imports it with a change set of type
`IMPORT` (`aws cloudformation create-change-set --change-set-type IMPORT`, with the table name as its identifier and a
template that adds only that resource to the deployed one): the pipeline only creates and updates.
