# Enable a secret for the portal

For the teams that own a secret in a connected account. The team decides, in the code of its own repository, whether the
portal can change a secret.

## Tag it

Add the tag `secrets-portal` with the value `enabled`, both in lower case, to a secret in `us-east-2`.

```yaml
  OrdersApiToken:
    Type: AWS::SecretsManager::Secret
    Properties:
      Name: example/orders/api-token
      Description: Token of the example orders service
      # Creates the first value. Never change this property again.
      GenerateSecretString:
        SecretStringTemplate: '{"username":"example-user"}'
        GenerateStringKey: password
      Tags:
        - {Key: secrets-portal, Value: enabled}
```

Create the secret with `GenerateSecretString` or without a value. Never write the value with `SecretString`.

If the secret has its own KMS key, the key needs the same tag, and its policy must allow the role
`iamr-useast2-accounts-secretswriter-org` to use `kms:Decrypt` and `kms:GenerateDataKey` through Secrets Manager.
Without this the change ends as failed.

## What the portal can change

| Secret | In the portal |
|---|---|
| Text, or JSON with an object | The whole value, or one text key of the first level of the JSON |
| Without a value yet | The first value: text or whole JSON |
| Rotates automatically | Listed, not changeable |
| Managed by another AWS service | Listed, not changeable |
| Replica of another Region | Listed, not changeable |
| Being deleted, or without the tag | Not listed |
| Binary | Not supported: do not tag it |

The portal never shows a value, and never creates, deletes or renames a secret. It keeps a record of each attempt and
sends a notice by email, without the value.

A change that fails or ends as unknown can leave the new value in a version that is not the current one. Whoever can
read the secret can read that version until a later change replaces it.

## When you deploy the secret again

| What your deployment changes | The value set in the portal |
|---|---|
| Nothing, or only tags, description or key | Stays |
| `SecretString`, `GenerateSecretString` or a parameter used in them | Replaced |
| The name | New secret: the previous one is deleted |

A resource that reads the value with a dynamic reference takes the new value only when that resource is updated. A
deployment does not compare these properties with the real value. With Terraform, try it first
on a test secret.

To stop the portal from changing a secret, remove the tag.
