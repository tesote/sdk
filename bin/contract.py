"""Compares what each SDK sends and reads with the API description in spec/.

Every SDK keeps its operations, with the parameter names it may send, in one table, the keys
each answer must have in a second one, its response fields in model files and its error classes
in one dispatcher. All are found by a text search, so one that is written another way is
reported as missing, never as fine. bin/check_parity.py runs it; the exceptions, with their
reasons, are under `contract` in spec/parity.yaml.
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
QUOTED = re.compile(r"\"([^\"\n]*)\"|'([^'\n]*)'|%w\[((?:[^\[\]]|\[\])*)\]")
# How a key of an answers table says what its value is: a list of objects, an object, a number.
KINDS = "[]{}#"
# A request that does not go through the table of operations.
DIRECT = re.compile(r"(?i)(?<![a-z])transport(?:\.|->)request\w*(?:<[^()]*>)?\(|\bclient\.Do\(")
SLASHES = r"/\*.*?\*/|(?<!:)//[^\n]*"


@dataclass(frozen=True)
class Source:
    """Where an SDK keeps its tables, models and errors, and how it writes them."""

    code: str
    table: str
    answers: str
    errors: str
    error: str  # an entry of the dispatcher: the code, the class
    models: str
    model: str  # the start of a model; its name is the first group
    field: str  # a name the model reads; the first group
    comment: str = SLASHES
    nested: str | None = None  # a name read from an object inside: that object, the name


SOURCES = {
    "ts": Source(
        code="packages/ts/src/**/*.ts",
        table="packages/ts/src/operations.ts",
        answers="packages/ts/src/answers.ts",
        errors="packages/ts/src/errors.ts",
        error=r"(?m)^  ([A-Z_]+): (\w+),",
        models="packages/ts/src/models/*.ts",
        model=r"export interface (\w+)",
        field=r"(?m)^  (\w+)\??:",
    ),
    "python": Source(
        code="packages/python/src/**/*.py",
        table="packages/python/src/tesote_sdk/_operations.py",
        answers="packages/python/src/tesote_sdk/_answers.py",
        errors="packages/python/src/tesote_sdk/errors.py",
        error=r'"([A-Z_]+)": (\w+),',
        models="packages/python/src/tesote_sdk/models.py",
        model=r"(?m)^class (\w+)",
        field=r'data\.get\("(\w+)"\)',
        comment=r'""".*?"""|#[^\n]*',
    ),
    "ruby": Source(
        code="packages/ruby/lib/**/*.rb",
        table="packages/ruby/lib/tesote_sdk/operations.rb",
        answers="packages/ruby/lib/tesote_sdk/answers.rb",
        errors="packages/ruby/lib/tesote_sdk/errors.rb",
        error=r"register\('([A-Z_]+)', (\w+)\)",
        models="packages/ruby/lib/tesote_sdk/models.rb",
        model=r"(\w+) = Struct\.new",
        field=r"(?:[(\s]:|hash\[')(\w+)(?=[,'\n])",
        comment=r"#[^\n]*",
    ),
    "java": Source(
        code="packages/java/src/main/**/*.java",
        table="packages/java/src/main/java/com/tesote/sdk/internal/Operation.java",
        answers="packages/java/src/main/java/com/tesote/sdk/internal/Answers.java",
        errors="packages/java/src/main/java/com/tesote/sdk/errors/ErrorDispatcher.java",
        error=r'case "([A-Z_]+)" -> new (\w+)\(',
        models="packages/java/src/main/java/com/tesote/sdk/models/*.java",
        model=r"\brecord (\w+)",
        field=r'@JsonProperty\("(\w+)"\)',
    ),
    "php": Source(
        code="packages/php/src/**/*.php",
        table="packages/php/src/Internal/Operations.php",
        answers="packages/php/src/Internal/Answers.php",
        errors="packages/php/src/Errors/ApiException.php",
        error=r"'([A-Z_]+)' => (\w+)::class",
        models="packages/php/src/Models/*.php",
        model=r"final class (\w+)",
        field=r"\$data\['(\w+)'\]",
        nested=r"\$(?:data\[')?((?<=\[')\w+(?='\])|client)(?:'\])?\['(\w+)'\]",
    ),
    "go": Source(
        code="go/**/*.go",
        table="go/internal/api/operations.go",
        answers="go/internal/api/answers.go",
        errors="go/errors_map.go",
        error=r'case "([A-Z_]+)":\s+return &(\w+)\{',
        models="go/models.go",
        model=r"type (\w+) struct",
        field=r'json:"(\w+)',
    ),
    "csharp": Source(
        code="packages/csharp/src/**/*.cs",
        table="packages/csharp/src/Internal/Operation.cs",
        answers="packages/csharp/src/Internal/Answers.cs",
        errors="packages/csharp/src/Errors/ErrorDispatcher.cs",
        error=r'"([A-Z_]+)" => new (\w+)\(',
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
        self.query: dict[str, set[str]] = {}
        self.body: dict[str, set[str]] = {}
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
        self.query[name] = {p["name"] for p in given if p["in"] == "query"}
        self.body[name] = set(fields(doc, json_schema(resolve(doc, operation.get("requestBody", {})))))
        for status, answer in operation["responses"].items():
            if str(status).startswith("2"):
                self.answers[name] = (doc, json_schema(resolve(doc, answer)))

    def called(self) -> re.Pattern[str]:
        """Finds a string that is an operation, or a path of the API with or without its verb."""
        roots = "|".join(sorted({re.escape(name.split("/")[1]) for name in self.query}))
        return re.compile(rf"[\"'`]((?:(?:GET|POST|PUT|PATCH|DELETE) )?/(?:{roots})(?:[/?][^\"'`\s]*)?)(?=[\"'`\s])")

    def places(self) -> Iterator[str]:
        """Every object of every answer, as "GET /path key key"."""

        def inside(doc: Any, schema: Any, place: str) -> Iterator[str]:
            found = fields(doc, schema)
            if found:
                yield place
            for name, value in found.items():
                yield from inside(doc, value, f"{place} {name}")

        for operation, (doc, schema) in self.answers.items():
            yield from inside(doc, schema, operation)

    def misread(self, operation: str, key: str) -> str | None:
        """What is wrong with a key of an answers table; None when the answer has it and it is so."""
        doc, schema = self.answers.get(operation, ({}, {}))
        steps = key.split(".")
        for at, step in enumerate(steps, 1):
            name = step.rstrip(KINDS)
            if name not in fields(doc, schema):
                return f"the answer has no {key}"
            schema = resolve(doc, fields(doc, schema)[name])
            written = step.removeprefix(name) or ("{}" if at < len(steps) else "")
            if written not in kinds(schema):
                return f"{key}: the answer has {' or '.join(name + kind for kind in kinds(schema))}"
        return None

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


def kinds(schema: Any) -> tuple[str, ...]:
    """The ways an answers table may write a value of this schema."""
    types = schema.get("type", [])
    if "items" in schema:
        return ("[]",)
    if "integer" in types or "number" in types:
        return ("", "#")
    return ("{}",) if "object" in types or "properties" in schema or "allOf" in schema else ("",)


class Sdk:
    """The tables, the models and the errors of one SDK, read from its source."""

    def __init__(self, root: Path, lang: str) -> None:
        self.root = root
        self.lang = lang
        self.source = SOURCES[lang]
        self.operations = self._entries(self.source.table)
        self.answers = self._entries(self.source.answers)
        self.models = dict(self._models())
        errors = root / self.source.errors
        self.errors = dict(re.findall(self.source.error, self._read(errors))) if errors.exists() else {}
        tables = {root / self.source.table, root / self.source.answers}
        self.other_code = {
            str(p.relative_to(root)): self._read(p)
            for p in sorted(root.glob(self.source.code))
            if p not in tables and not p.name.endswith("_test.go")
        }

    def _entries(self, table: str) -> dict[str, set[str]]:
        path = self.root / table
        found = self._table(self._read(path)) if path.exists() else ()
        return {plain(name): names for name, names in found}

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
    def __init__(self, root: Path, errors: list[dict[str, Any]], exceptions: dict[str, Any]) -> None:
        self.root = root
        self.api = Description(root / "spec")
        self.codes = {
            line for line in (root / "spec/error_codes.txt").read_text().splitlines() if line and line[0] != "#"
        }
        self.exceptions = exceptions
        self.not_covered = {plain(name) for name in exceptions["not_covered"]}
        self.undocumented = {plain(op): set(names) for op, names in exceptions["undocumented"].items()}
        self.modelled = {place_of(place) for model in exceptions["models"] for place in model["from"]}
        self.error_classes = {code: [camel(code)] for code in self.codes}
        self.error_classes |= {error["code"]: [error["class"]] for error in errors}
        for code, names in exceptions["other_error_classes"].items():
            self.error_classes[code] = [*self.error_classes[code], *names]

    def stale_exceptions(self) -> list[str]:
        """Exceptions that the description no longer needs, or that name nothing."""
        known = set(self.api.query) | self.codes
        problems = [f"not_covered: the API has no {name}" for name in sorted(self.not_covered - known)]
        for operation, names in self.undocumented.items():
            documented = names & (self.api.query.get(operation, names) | self.api.body.get(operation, names))
            problems += [f"undocumented: {operation} {name} is in the description" for name in sorted(documented)]
        for model in self.exceptions["models"]:
            problems += [f"models: the API has no {place}" for place in model["from"] if not self.api.fields_at(place)]
            has = set().union(*(self.api.fields_at(place) for place in model["from"]))
            for name in model.get("own", {}):
                if name.split(":")[-1] in has:
                    problems.append(f"own: {model['from'][0]} {name} is in the description")
            for name in model.get("unread", {}):
                if name.split(":")[-1] not in has:
                    problems.append(f"unread: {model['from'][0]} {name} is not in the description")
            for place, names in model.get("absent", {}).items():
                here = self.api.fields_at(place) if place in model["from"] else set(names)
                problems += [f"absent: {place} {name} is in the description" for name in sorted(here & set(names))]
        return problems

    def problems(self, lang: str) -> list[str]:
        sdk = Sdk(self.root, lang)
        return [*self._operations(sdk), *self._calls(sdk), *self._answers(sdk), *self._codes(sdk), *self._models(sdk)]

    def _operations(self, sdk: Sdk) -> Iterator[str]:
        for operation in sorted(set(self.api.query) - set(sdk.operations) - self.not_covered):
            yield f"{operation}: not in {sdk.source.table}"
        for operation, sent in sorted(sdk.operations.items()):
            if operation not in self.api.query:
                yield f"{operation}: the API has no such operation"
                continue
            # The SDKs send the parameters of a GET in the query, those of anything else in the body.
            query, body = self.api.query[operation], self.api.body[operation]
            read, other, elsewhere = (query, body, "body") if operation.startswith("GET ") else (body, query, "query")
            read = read | self.undocumented.get(operation, set())
            for name in sorted(sent & other - read):
                yield f"{operation}: the API reads {name} from the {elsewhere}"
            for name in sorted(sent - other - read):
                yield f"{operation}: the API has no parameter {name}"
            for name in sorted((read | other) - sent):
                yield f"{operation}: the parameter {name} cannot be sent"

    def _calls(self, sdk: Sdk) -> Iterator[str]:
        pattern = self.api.called()
        called = {plain(name) for code in sdk.other_code.values() for name in pattern.findall(code)}
        for name in sorted(called - set(sdk.operations)):
            yield f"{name}: called, and not in {sdk.source.table}"
        for name in sorted(set(sdk.operations) - called):
            yield f"{name}: in {sdk.source.table}, and never called"
        for file, code in sdk.other_code.items():
            if DIRECT.search(code):
                yield f"{file}: a request that does not go through {sdk.source.table}"

    def _answers(self, sdk: Sdk) -> Iterator[str]:
        """Without a key it must have, an answer is an error; so each one has to be named, and to exist."""
        files = {plain(name) for name in self.exceptions["files"]}
        for operation in sorted((set(sdk.operations) & set(self.api.query)) - files - set(sdk.answers)):
            yield f"{operation}: not in {sdk.source.answers}"
        for operation, keys in sorted(sdk.answers.items()):
            wrong = [self.api.misread(operation, key) for key in sorted(keys)]
            yield from (f"{operation}: {problem}" for problem in wrong if problem)
            if operation not in self.modelled:
                # An envelope: the SDK takes out what it has a key for, and drops the rest.
                read = {re.split(r"\W", key)[0] for key in keys}
                for name in sorted(self.api.fields_at(operation) - read):
                    yield f"{operation}: the field {name} of the answer is dropped"

    def _codes(self, sdk: Sdk) -> Iterator[str]:
        for code in sorted(self.codes - self.not_covered):
            if code not in sdk.errors:
                yield f"{code}: no error for this code"
            elif stem(sdk.errors[code]) not in map(stem, self.error_classes[code]):
                yield f"{code}: raises {sdk.errors[code]}, not {self.error_classes[code][0]}"

    def _models(self, sdk: Sdk) -> Iterator[str]:
        def here(names: Any) -> set[str]:
            """The names for this SDK: "name", or "lang:name" for one SDK only."""
            return {n.split(":")[-1] for n in names or [] if ":" not in n or n.startswith(f"{sdk.lang}:")}

        specific = {n.split(":")[1] for m in self.exceptions["models"] for n in m["classes"] if n.startswith(f"{sdk.lang}:")}
        seen = set(self.exceptions["removed_models"])
        for model in self.exceptions["models"]:
            own = {n.split(":")[1] for n in model["classes"] if n.startswith(f"{sdk.lang}:")}
            classes = (own or here(model["classes"]) - specific) & set(sdk.models)
            seen |= classes
            if not classes and sdk.lang not in model.get("not_in", {}):
                yield f"{model['from'][0]}: no model for this answer"
            # Each route by itself: a field that only one of them lost reads as empty there.
            for place in model["from"]:
                documented = self.api.fields_at(place)
                known = documented | here(model.get("own")) | set(model.get("absent", {}).get(place, []))
                for name in sorted(classes):
                    for field in sorted(sdk.models[name] - known):
                        yield f"{name}.{field}: {place} has no such field"
                    for field in sorted(documented - sdk.models[name] - here(model.get("unread"))):
                        yield f"{name}: the field {field} of {place} is dropped"
        for place in self.api.places():
            verb, path, *inside = place.split()
            # An answer itself needs none: _answers looks at the envelopes.
            if inside and place not in self.modelled and f"{verb} {path}" not in self.not_covered:
                yield f"{place}: under no model in spec/parity.yaml"
        for name in sorted(set(sdk.models) - seen):
            if sdk.models[name]:
                yield f"{name}: not under contract.models in spec/parity.yaml"


def place_of(place: str) -> str:
    """A place of the manifest as Description.places writes it."""
    verb, path, *keys = place.split()
    return " ".join([plain(f"{verb} {path}"), *keys])


def camel(code: str) -> str:
    """QUERY_TIMEOUT as QueryTimeoutError."""
    return "".join(word.capitalize() for word in code.removesuffix("_ERROR").split("_")) + "Error"


def stem(name: str) -> str:
    """The class without what the languages write apart: Error or Exception, and the case of API."""
    return re.sub(r"(Error|Exception)$", "", name).lower()
