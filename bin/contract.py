"""Compares what each SDK sends and reads with the API description in spec/.

Every SDK keeps its operations, with the parameter names it may send, in one table, and its
response fields in model files. Both are found by a text search, so a table or a model that is
written another way is reported as missing, never as fine. bin/check_parity.py runs it; the
exceptions, with their reasons, are under `contract` in spec/parity.yaml.
"""

from __future__ import annotations

import re
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

import yaml

VERBS = ("get", "post", "put", "patch", "delete")
OPERATION = re.compile(r"(?:GET|POST|PUT|PATCH|DELETE) /\S*")
QUOTED = re.compile(r"\"([^\"\n]*)\"|'([^'\n]*)'|%w\[([^\]]*)\]")
# A string that starts with an operation or with a path of the API.
CALLED = re.compile(r"[\"'`]((?:GET|POST|PUT|PATCH|DELETE) /[^\"'`\s]*|/v[1-9]/[^\"'`\s]*)")
SLASHES = r"/\*.*?\*/|(?<!:)//[^\n]*"


@dataclass(frozen=True)
class Source:
    """Where an SDK keeps its table of operations and its models, and how it writes them."""

    code: str
    table: str
    models: str
    model: str  # the start of a model; its name is the first group
    field: str  # a name the model reads; the first group
    comment: str = SLASHES
    nested: str | None = None  # a name read from an object inside: that object, the name


SOURCES = {
    "ts": Source(
        code="packages/ts/src/**/*.ts",
        table="packages/ts/src/operations.ts",
        models="packages/ts/src/models/*.ts",
        model=r"export interface (\w+)",
        field=r"(?m)^  (\w+)\??:",
    ),
    "python": Source(
        code="packages/python/src/**/*.py",
        table="packages/python/src/tesote_sdk/_operations.py",
        models="packages/python/src/tesote_sdk/models.py",
        model=r"(?m)^class (\w+)",
        field=r'data\.get\("(\w+)"\)',
        comment=r'""".*?"""|#[^\n]*',
    ),
    "ruby": Source(
        code="packages/ruby/lib/**/*.rb",
        table="packages/ruby/lib/tesote_sdk/operations.rb",
        models="packages/ruby/lib/tesote_sdk/models.rb",
        model=r"(\w+) = Struct\.new",
        field=r"(?:[(\s]:|hash\[')(\w+)(?=[,'\n])",
        comment=r"#[^\n]*",
    ),
    "java": Source(
        code="packages/java/src/main/**/*.java",
        table="packages/java/src/main/java/com/tesote/sdk/internal/Operation.java",
        models="packages/java/src/main/java/com/tesote/sdk/models/*.java",
        model=r"\brecord (\w+)",
        field=r'@JsonProperty\("(\w+)"\)',
    ),
    "php": Source(
        code="packages/php/src/**/*.php",
        table="packages/php/src/Internal/Operations.php",
        models="packages/php/src/Models/*.php",
        model=r"final class (\w+)",
        field=r"\$data\['(\w+)'\]",
        nested=r"\$(?:data\[')?((?<=\[')\w+(?='\])|client)(?:'\])?\['(\w+)'\]",
    ),
    "go": Source(
        code="go/**/*.go",
        table="go/internal/api/operations.go",
        models="go/models.go",
        model=r"type (\w+) struct",
        field=r'json:"(\w+)',
    ),
    "csharp": Source(
        code="packages/csharp/src/**/*.cs",
        table="packages/csharp/src/Internal/Operation.cs",
        models="packages/csharp/src/Models/*.cs",
        model=r"\brecord (\w+)",
        field=r'JsonPropertyName\("(\w+)"\)',
    ),
}


def plain(operation: str) -> str:
    """The operation with nameless placeholders: the SDKs and the description name them apart."""
    return re.sub(r"\{\w*\}", "{}", operation)


class Description:
    """The operations of the API, from spec/v1.openapi.yaml and spec/v2.openapi.yaml."""

    def __init__(self, spec: Path) -> None:
        self.parameters: dict[str, set[str]] = {}
        self.answers: dict[str, tuple[Any, Any]] = {}
        for file in sorted(spec.glob("*.openapi.yaml")):
            doc = yaml.safe_load(file.read_text(encoding="utf-8"))
            for path, item in doc["paths"].items():
                for verb in VERBS:
                    if verb in item:
                        self._add(doc, path, item, verb)

    def _add(self, doc: Any, path: str, item: Any, verb: str) -> None:
        operation = item[verb]
        servers = operation.get("servers") or item.get("servers") or doc["servers"]
        prefix = urlsplit(servers[0]["url"]).path.removeprefix("/api").rstrip("/")
        name = plain(f"{verb.upper()} {prefix}{path}")
        given = [resolve(doc, p) for p in [*item.get("parameters", []), *operation.get("parameters", [])]]
        names = {p["name"] for p in given if p["in"] == "query"}
        body = resolve(doc, operation.get("requestBody", {}))
        names |= set(fields(doc, json_schema(body)))
        self.parameters[name] = names
        for status, answer in operation["responses"].items():
            if str(status).startswith("2"):
                self.answers[name] = (doc, json_schema(resolve(doc, answer)))

    def fields_at(self, place: str) -> set[str]:
        """The names of the object at "GET /path key key"; none when there is no such object."""
        verb, path, *keys = place.split()
        doc, schema = self.answers.get(plain(f"{verb} {path}"), ({}, {}))
        for key in keys:
            schema = fields(doc, schema).get(key, {})
        return set(fields(doc, schema))


def resolve(doc: Any, node: Any) -> Any:
    while "$ref" in node:
        target = doc
        for part in node["$ref"].removeprefix("#/").split("/"):
            target = target[part]
        node = target
    return node


def json_schema(node: Any) -> Any:
    return node.get("content", {}).get("application/json", {}).get("schema", {})


def fields(doc: Any, schema: Any) -> dict[str, Any]:
    """The properties of an object, of the objects of a list, or of all parts of a schema."""
    schema = resolve(doc, schema)
    if "items" in schema:
        return fields(doc, schema["items"])
    found = dict(schema.get("properties", {}))
    for part in [*schema.get("allOf", []), *schema.get("oneOf", []), *schema.get("anyOf", [])]:
        found.update(fields(doc, part))
    return found


class Sdk:
    """The operations and the models of one SDK, read from its source."""

    def __init__(self, root: Path, lang: str) -> None:
        self.root = root
        self.lang = lang
        self.source = SOURCES[lang]
        table = root / self.source.table
        self.operations = dict(self._table(self._read(table))) if table.exists() else {}
        self.models = dict(self._models())
        self.other_code = "\n".join(
            self._read(p) for p in sorted(root.glob(self.source.code)) if p != table and not p.name.endswith("_test.go")
        )

    def _read(self, path: Path) -> str:
        return re.sub(self.source.comment, "", path.read_text(encoding="utf-8"), flags=re.DOTALL)

    @staticmethod
    def _table(text: str) -> Iterator[tuple[str, set[str]]]:
        """Each operation, and the quoted names after it, up to the next one or the end of its brackets."""
        starts = [m for m in QUOTED.finditer(text) if OPERATION.fullmatch(m[1] or m[2] or "")]
        for start, following in zip(starts, [*starts[1:], None]):
            entry = text[start.end() : following.start() if following else None]
            entry = entry.removeprefix("]")  # the end of ["GET /x"]
            depth = 0
            for at, char in enumerate(entry):
                depth += (char in "([{") - (char in ")]}")
                if depth < 0:
                    entry = entry[:at]
                    break
            names = " ".join(m[1] or m[2] or m[3] or "" for m in QUOTED.finditer(entry))
            yield start[1] or start[2], set(names.split())

    def _models(self) -> Iterator[tuple[str, set[str]]]:
        for path in sorted(self.root.glob(self.source.models)):
            text = self._read(path)
            starts = list(re.finditer(self.source.model, text))
            for start, following in zip(starts, [*starts[1:], None]):
                block = text[start.end() : following.start() if following else None]
                yield start[1], set(re.findall(self.source.field, block))
                inside: dict[str, set[str]] = {}
                for owner, name in re.findall(self.source.nested, block) if self.source.nested else []:
                    inside.setdefault(owner, set()).add(name)
                yield from ((f"{start[1]}.{owner}", names) for owner, names in inside.items())


class Contract:
    def __init__(self, root: Path, exceptions: dict[str, Any]) -> None:
        self.root = root
        self.api = Description(root / "spec")
        self.codes = {
            line for line in (root / "spec/error_codes.txt").read_text().splitlines() if line and line[0] != "#"
        }
        self.exceptions = exceptions
        self.not_covered = {plain(name) for name in exceptions["not_covered"]}
        self.undocumented = {plain(op): set(names) for op, names in exceptions["undocumented"].items()}

    def stale_exceptions(self) -> list[str]:
        """Exceptions that the description no longer needs, or that name nothing."""
        known = set(self.api.parameters) | self.codes
        problems = [f"not_covered: the API has no {name}" for name in sorted(self.not_covered - known)]
        for operation, names in self.undocumented.items():
            documented = names & self.api.parameters.get(operation, names)
            problems += [f"undocumented: {operation} {name} is in the description" for name in sorted(documented)]
        for model in self.exceptions["models"]:
            problems += [f"models: the API has no {place}" for place in model["from"] if not self.api.fields_at(place)]
            has = self._documented(model)
            for name in model.get("own", {}):
                if name.split(":")[-1] in has:
                    problems.append(f"own: {model['from'][0]} {name} is in the description")
            for name in model.get("unread", {}):
                if name.split(":")[-1] not in has:
                    problems.append(f"unread: {model['from'][0]} {name} is not in the description")
        return problems

    def problems(self, lang: str) -> list[str]:
        sdk = Sdk(self.root, lang)
        return [*self._operations(sdk), *self._codes(sdk), *self._models(sdk)]

    def _operations(self, sdk: Sdk) -> Iterator[str]:
        table = {plain(name): names for name, names in sdk.operations.items()}
        for operation in sorted(set(self.api.parameters) - set(table) - self.not_covered):
            yield f"{operation}: not in {sdk.source.table}"
        for operation, sent in sorted(table.items()):
            if operation not in self.api.parameters:
                yield f"{operation}: the API has no such operation"
                continue
            documented = self.api.parameters[operation]
            for name in sorted(sent - documented - self.undocumented.get(operation, set())):
                yield f"{operation}: the API has no parameter {name}"
            for name in sorted(documented - sent):
                yield f"{operation}: the parameter {name} cannot be sent"
        called = {plain(name) for name in CALLED.findall(sdk.other_code)}
        for name in sorted(called - set(table)):
            yield f"{name}: called, and not in {sdk.source.table}"
        for name in sorted(set(table) - called):
            yield f"{name}: in {sdk.source.table}, and never called"

    def _codes(self, sdk: Sdk) -> Iterator[str]:
        for code in sorted(self.codes - self.not_covered):
            if not re.search(rf"\b{code}\b", sdk.other_code):
                yield f"{code}: no error for this code"

    def _documented(self, model: Any) -> set[str]:
        return set().union(*(self.api.fields_at(place) for place in model["from"]))

    def _models(self, sdk: Sdk) -> Iterator[str]:
        def here(names: Any) -> set[str]:
            """The names for this SDK: "name", or "lang:name" for one SDK only."""
            return {n.split(":")[-1] for n in names or [] if ":" not in n or n.startswith(f"{sdk.lang}:")}

        specific = {n.split(":")[1] for m in self.exceptions["models"] for n in m["classes"] if n.startswith(f"{sdk.lang}:")}
        seen = set(self.exceptions["removed_models"])
        for model in self.exceptions["models"]:
            place = model["from"][0]
            own = {n.split(":")[1] for n in model["classes"] if n.startswith(f"{sdk.lang}:")}
            classes = (own or here(model["classes"]) - specific) & set(sdk.models)
            seen |= classes
            if not classes:
                if sdk.lang not in model.get("not_in", {}):
                    yield f"{place}: no model for this answer"
                continue
            documented = self._documented(model)
            for name in sorted(classes):
                for field in sorted(sdk.models[name] - documented - here(model.get("own"))):
                    yield f"{name}.{field}: {place} has no such field"
                for field in sorted(documented - sdk.models[name] - here(model.get("unread"))):
                    yield f"{name}: the field {field} of {place} is dropped"
        for name in sorted(set(sdk.models) - seen):
            if sdk.models[name]:
                yield f"{name}: not under contract.models in spec/parity.yaml"
