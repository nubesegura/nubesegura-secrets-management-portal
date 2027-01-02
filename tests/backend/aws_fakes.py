"""In-memory AWS of the change tests. Every SDK error carries the marked value in its message."""

from typing import Any

from botocore.exceptions import ClientError, ReadTimeoutError

MARKED = "MARKED-fake-value"
ACCOUNT = "111111111111"
TAGS = [{"Key": "secrets-portal", "Value": "enabled"}]


def client_error(code: str, message: str = "") -> ClientError:
    error: Any = {"Error": {"Code": code, "Message": f"{message} {MARKED}"}}
    return ClientError(error, "Operation")


def conflict() -> ClientError:
    return client_error("ConditionalCheckFailedException")


class Table:
    """One item per key, with the two conditions that the store relies on."""

    def __init__(self, failure: Exception | None = None) -> None:
        self.items: dict[str, dict[str, Any]] = {}
        self.failure = failure
        # By operation: failures raised before it acts, and replies lost after it acted.
        self.fail: dict[str, list[Exception]] = {}
        self.lose: dict[str, int] = {}

    def _before(self, operation: str) -> None:
        if self.failure:
            raise self.failure
        if self.fail.get(operation):
            raise self.fail[operation].pop(0)

    def _after(self, operation: str) -> None:
        if self.lose.get(operation):
            self.lose[operation] -= 1
            raise ReadTimeoutError(endpoint_url="https://x")

    def put_item(self, **request: Any) -> None:
        self._before("put_item")
        assert request["ConditionExpression"] == "attribute_not_exists(change_id)"
        key = request["Item"]["change_id"]["S"]
        if key in self.items:
            raise conflict()
        self.items[key] = dict(request["Item"])

    def update_item(self, **request: Any) -> None:
        self._before("update_item")
        item = self.items.get(request["Key"]["change_id"]["S"])
        once = "attribute_not_exists(#result)" in request["ConditionExpression"]
        if item is None or (once and "result" in item):
            raise conflict()
        names = request.get("ExpressionAttributeNames", {})
        for assignment in request["UpdateExpression"].removeprefix("SET ").split(", "):
            name, value = assignment.split(" = ")
            item[names.get(name, name)] = request["ExpressionAttributeValues"][value]
        self._after("update_item")

    def get_item(self, **request: Any) -> dict[str, Any]:
        self._before("get_item")
        assert request["ConsistentRead"]
        item = self.items.get(request["Key"]["change_id"]["S"])
        return {"Item": item} if item else {}


class Topic:
    def __init__(self) -> None:
        self.sent: list[dict[str, Any]] = []
        self.failure: Exception | None = None

    def publish(self, **request: Any) -> None:
        if self.failure:
            raise self.failure
        self.sent.append(request)


class Secrets:
    """One secret with its versions and stages, as Secrets Manager moves them.

    `fail` raises before an operation acts; `lose` lets it act and then loses the reply.
    """

    def __init__(self, value: str | None = f'{{"password":"{MARKED}-old","port":5432}}') -> None:
        self.versions: dict[str, str] = {} if value is None else {"v1": value}
        self.stages: dict[str, str] = {} if value is None else {"AWSCURRENT": "v1"}
        self.metadata: dict[str, Any] = {"Tags": TAGS}
        self.fail: dict[str, list[Exception]] = {}
        self.lose: dict[str, int] = {}
        self.calls: list[str] = []
        self.listed: list[dict[str, Any]] = []
        self.roles: list[dict[str, Any]] = []

    def _before(self, operation: str) -> None:
        self.calls.append(operation)
        if self.fail.get(operation):
            raise self.fail[operation].pop(0)

    def _after(self, operation: str) -> None:
        if self.lose.get(operation):
            self.lose[operation] -= 1
            raise ReadTimeoutError(endpoint_url="https://x")

    def assume_role(self, **request: Any) -> dict[str, Any]:
        self._before("assume_role")
        self.roles.append(request)
        return {"Credentials": {"AccessKeyId": "a", "SecretAccessKey": "b", "SessionToken": "c"}}

    def describe_secret(self, SecretId: str) -> dict[str, Any]:
        self._before("describe")
        stages: dict[str, list[str]] = {}
        for stage, version in self.stages.items():
            stages.setdefault(version, []).append(stage)
        return {"ARN": SecretId, "Name": "demo/app/database", "VersionIdsToStages": stages} | self.metadata

    def get_secret_value(self, SecretId: str, VersionId: str, VersionStage: str) -> dict[str, Any]:
        self._before("get")
        if self.stages.get(VersionStage) != VersionId:
            raise client_error("ResourceNotFoundException")
        return {"SecretString": self.versions[VersionId]}

    def put_secret_value(self, **request: Any) -> None:
        self._before("put")
        version = request["ClientRequestToken"]
        if version in self.versions:
            # A token already used: the same content changes nothing, another content is refused.
            if self.versions[version] != request["SecretString"]:
                raise client_error("ResourceExistsException")
            return
        self.versions[version] = request["SecretString"]
        for stage in request["VersionStages"]:
            self.stages[stage] = version
        self.stages.setdefault("AWSCURRENT", version)
        self._after("put")

    def update_secret_version_stage(self, **request: Any) -> None:
        stage = request["VersionStage"]
        self._before("move" if stage == "AWSCURRENT" else "drop")
        previous = request["RemoveFromVersionId"]
        if self.stages.get(stage) != previous:
            raise client_error("InvalidParameterException")
        if "MoveToVersionId" not in request:
            del self.stages[stage]
            return
        self.stages[stage] = request["MoveToVersionId"]
        self.stages["AWSPREVIOUS"] = previous
        self._after("move")

    def someone_else_writes(self) -> None:
        self.versions["other"] = "{}"
        self.stages["AWSPREVIOUS"], self.stages["AWSCURRENT"] = self.stages.get("AWSCURRENT", "other"), "other"

    def list_secrets(self, **request: Any) -> dict[str, Any]:
        self._before("list")
        token = int(request.get("NextToken", 0))
        page = self.listed[token : token + request["MaxResults"]]
        following = token + len(page)
        return {"SecretList": page} | ({"NextToken": str(following)} if following < len(self.listed) else {})


class Register:
    """The register and the records table, as one transaction writes them.

    `fail` raises before an operation acts; `lose` lets it act and then loses the reply.
    """

    def __init__(self, records: Table | None = None) -> None:
        self.records = records or Table()
        self.entries: dict[tuple[str, str], dict[str, Any]] = {}
        self.fail: dict[str, list[Exception]] = {}
        self.lose: dict[str, int] = {}
        self.sent: list[str] = []
        self.scans: list[dict[str, Any]] = []
        self.page = 1000
        self.tokens: set[str] = set()

    def _before(self, operation: str) -> None:
        if self.fail.get(operation):
            raise self.fail[operation].pop(0)

    def get_item(self, **request: Any) -> dict[str, Any]:
        self._before("get")
        assert request["ConsistentRead"]
        item = self.entries.get((request["Key"]["account"]["S"], request["Key"]["secret"]["S"]))
        return {"Item": dict(item)} if item else {}

    def scan(self, **request: Any) -> dict[str, Any]:
        self._before("scan")
        assert request["ConsistentRead"]
        self.scans.append(request)
        start = request.get("ExclusiveStartKey", {}).get("offset", 0)
        items = list(self.entries.values())
        more = {"LastEvaluatedKey": {"offset": start + self.page}} if start + self.page < len(items) else {}
        return {"Items": items[start : start + self.page]} | more

    def transact_write_items(self, **request: Any) -> None:
        # The exact request, to compare a resend with the first try.
        self.sent.append(repr(request))
        self._before("transact")
        token = request["ClientRequestToken"]
        if token not in self.tokens:
            self._apply(*request["TransactItems"])
            self.tokens.add(token)
        if self.lose.get("transact"):
            self.lose["transact"] -= 1
            raise ReadTimeoutError(endpoint_url="https://x")

    def _apply(self, record: dict[str, Any], change: dict[str, Any]) -> None:
        ((operation, write),) = change.items()
        assert write["TableName"] == "register"
        key_of = write["Item"] if operation == "Put" else write["Key"]
        key = (key_of["account"]["S"], key_of["secret"]["S"])
        current = self.entries.get(key)
        if operation == "Put":
            assert write["ConditionExpression"] == "attribute_not_exists(account)"
            holds = current is None
        else:
            assert write["ConditionExpression"] == "#version = :opened"
            holds = current is not None and current["version"] == write["ExpressionAttributeValues"][":opened"]
        # The record of an edit is new; the one of a change gets its new date once.
        if "Put" in record:
            put = record["Put"]
            assert (put["TableName"], put["ConditionExpression"]) == ("table", "attribute_not_exists(change_id)")
            change_id = put["Item"]["change_id"]["S"]
            refused, item = change_id in self.records.items, dict(put["Item"])
        else:
            update = record["Update"]
            condition = "attribute_exists(change_id) AND attribute_not_exists(next_date)"
            assert (update["TableName"], update["ConditionExpression"]) == ("table", condition)
            assert update["UpdateExpression"] == "SET next_date = :date"
            change_id = update["Key"]["change_id"]["S"]
            stored = self.records.items.get(change_id)
            refused = stored is None or "next_date" in stored
            item = (stored or {}) | {"next_date": update["ExpressionAttributeValues"][":date"]}
        reasons = [refused, not holds]
        if any(reasons):
            raise cancelled(*("ConditionalCheckFailed" if failed else "None" for failed in reasons))
        self.records.items[change_id] = item
        if operation == "Put":
            self.entries[key] = dict(write["Item"])
        elif operation == "Delete":
            del self.entries[key]
        else:
            values, names = write["ExpressionAttributeValues"], write["ExpressionAttributeNames"]
            for assignment in write["UpdateExpression"].removeprefix("SET ").split(", "):
                name, value = assignment.split(" = ")
                current[names[name]] = values[value]  # type: ignore[index]


def cancelled(*codes: str) -> ClientError:
    error = client_error("TransactionCanceledException")
    error.response["CancellationReasons"] = [{"Code": code} for code in codes]
    return error
