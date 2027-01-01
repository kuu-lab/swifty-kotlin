#!/usr/bin/env python3
"""Inventory non-common JVM Kotlin declarations against Native sources and JVM metadata."""

import argparse
import base64
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from typing import NamedTuple
from zipfile import ZipFile


HERE = Path(__file__).resolve().parent
STDLIB = HERE.parents[1] / "Sources/CompilerCore/Stdlib"
JARS = ("kotlin-compiler.jar", "kotlin-stdlib.jar", "kotlin-reflect.jar", "kotlin-metadata-jvm.jar")


def digest(path):
    with path.open("rb") as file:
        result = hashlib.sha256()
        for block in iter(lambda: file.read(1024 * 1024), b""):
            result.update(block)
        return result.hexdigest()


class Source(NamedTuple):
    path: str
    line: str
    package: str
    owner: str
    name: str
    kind: str
    visibility: str
    modifiers: str
    generics: str
    constraints: str
    receiver: str
    parameters: str
    result: str
    body: str
    receiver_key: str
    argument_key: str

    @property
    def key(self):
        return self.package, self.owner, self.kind, self.name, self.receiver_key, self.argument_key

    @property
    def signature(self):
        return {
            "parameters": self.parameters.split("\x1f") if self.parameters else [],
            "result": self.result, "receiver": self.receiver, "type_parameters": self.generics,
            "constraints": self.constraints, "modifiers": self.modifiers, "visibility": self.visibility,
        }


class Method(NamedTuple):
    package: str
    owner: str
    kind: str
    name: str
    receiver: str
    arguments: str
    result: str
    part: str
    facade: str
    jvm_name: str
    descriptor: str
    generic_signature: str
    visibility: str
    access_hex: str
    inline: str
    inline_only: str

    @property
    def key(self):
        def simple_name(value):
            return re.sub(r"(?:[\w$]+[/.])+", "", value)
        return self.package, self.owner, self.kind, self.name, simple_name(self.receiver), simple_name(self.arguments)

    @property
    def private(self):
        return bool(self.access_hex and int(self.access_hex, 16) & 2)


def toolchain(home):
    if home is None:
        launcher = shutil.which("kotlinc")
        if not launcher:
            raise SystemExit("Set --kotlin-home to the unpacked Kotlin 2.4.20 compiler.")
        home = Path(launcher).resolve().parents[1]
    jars = [home.resolve() / "lib" / name for name in JARS]
    for jar in jars:
        if not jar.is_file():
            raise SystemExit(f"Missing Kotlin tool: {jar}")
        with ZipFile(jar) as archive:
            manifest = archive.read("META-INF/MANIFEST.MF").splitlines()
            if b"Implementation-Version: 2.4.20" not in manifest:
                raise SystemExit(f"Expected Kotlin 2.4.20: {jar}")
    return jars


def expand(text, path):
    """Read the header/body syntax in BundledStdlibTemplate.swift for comparison only."""
    outputs, header, body = {}, [], []
    current = None
    include = None
    for line in text.removesuffix("\n").split("\n"):
        if not line.startswith("//@"):
            if "{{" in line.replace("{{T}}", ""):
                raise ValueError(f"{path}: unknown placeholder")
            if current is not None:
                current.append((include, line))
            elif line and not line.startswith("//"):
                raise ValueError(f"{path}: text before header")
            continue
        words = line[3:].split()
        if not words:
            raise ValueError(f"{path}: empty directive")
        action, *args = words
        if action == "file" and len(args) >= 2 and current is None:
            name = args[0]
            if "/" in name or name in outputs:
                raise ValueError(f"{path}: invalid output {name}")
            outputs[name] = args[1:]
        elif action == "header" and not args and current is None:
            current = header
        elif action == "body" and not args and current is header:
            current = body
        elif action in ("only", "except") and current is body and include is None and args:
            include = (action == "only", args)
        elif action == "else" and not args and include is not None:
            include = (not include[0], include[1])
        elif action == "end" and not args and include is not None:
            include = None
        elif action != "note":
            raise ValueError(f"{path}: unexpected {line}")
    if include is not None or not outputs or current is not body:
        raise ValueError(f"{path}: incomplete template")
    header_text = "".join(line + "\n" for _, line in header)
    for name, types in outputs.items():
        bodies = []
        for typ in types:
            if typ == "@jvm":
                continue
            lines = [line.replace("{{T}}", typ) for cond, line in body
                     if cond is None or (typ in cond[1]) == cond[0]]
            while lines and not lines[-1]:
                lines.pop()
            bodies.append("\n".join(lines))
        yield path.with_name(name + ".kt"), header_text + "\n\n".join(bodies) + "\n"


def candidates(manifest):
    if manifest.get("schemaVersion") != 2:
        raise ValueError("Expected JVM manifest schema 2")
    selected = {}
    for entry in manifest["declarations"]:
        path = entry["path"]
        if entry.get("commonSource") or not path.startswith("kotlin/"):
            continue
        if not path.endswith(".kt") or ".." in Path(path).parts or "jvm/" + path in selected:
            raise ValueError(f"Review new non-common manifest path: {path}")
        selected["jvm/" + path] = entry
    return selected


def source_input(paths):
    result = bytearray()
    hashes = {}
    seen = set()

    def add(key, data):
        if key in seen or any(c in key for c in "\r\n\t"):
            raise ValueError(f"Duplicate or invalid source path: {key}")
        seen.add(key)
        result.extend(key.encode() + b"\t" + base64.b64encode(data) + b"\n")

    for key in sorted(paths):
        content = (STDLIB / key).read_bytes()
        hashes[key] = hashlib.sha256(content).hexdigest()
        add(key, content)
    for path in sorted(STDLIB.rglob("*")):
        relative = path.relative_to(STDLIB)
        if relative.parts[0] in {"jvm", "wasm"} or not path.name.endswith((".kt", ".kt.tmpl")):
            continue
        key = relative.as_posix()
        content = path.read_bytes()
        hashes[key] = hashlib.sha256(content).hexdigest()
        if path.name.endswith(".kt"):
            add(key, content)
        else:
            for output, text in expand(content.decode(), relative):
                add(key + "#" + output.name, text.encode())
    return result, hashes


def extract(jars, inputs, provider):
    with tempfile.TemporaryDirectory() as tmp:
        classpath = os.pathsep.join(map(str, jars))
        subprocess.run(["javac", "-proc:none", "-encoding", "UTF-8", "-cp", classpath, "-d", tmp,
                        HERE / "Declarations.java", HERE / "Producer.java"], check=True)

        def run(main, row, *args, data=None):
            result = subprocess.run(["java", "-Xmx580m", "-Dfile.encoding=UTF-8",
                                     "-cp", tmp + os.pathsep + classpath, main, *args],
                                    input=data, stdout=subprocess.PIPE, check=True)
            return [row(*line.split("\t")) for line in result.stdout.decode().split("\n") if line]

        sources = run("Declarations", Source, data=inputs)
        stock = run("Producer", Method, jars[1])
        own = run("Producer", Method, provider) if provider else None
        if not stock or own == []:
            raise ValueError("Expected kotlin/ classes with readable function metadata in the stdlib JAR")
        return sources, stock, own


# Track the owner after a migration removes its last non-common manifest entry.
OWNER_PRS = {
    "kotlin/time/TimedValue.kt": 23343,
    "kotlin/time/DurationParsing.kt": 23422,
    "kotlin/collections/IterableAsSequence.kt": 29522,
    "kotlin/collections/ArrayRequireNoNulls.kt": 29626,
    "kotlin/text/StringsNullableFloatingParsers.kt": 29643,
}
PROJECT = "https://github.com/kuu-lab/swifty-kotlin"
NUMERIC = r"(?:Byte|Short|Int|Long|Float|Double)"
SHARED = {
    ("kotlin.collections", "average"): rf"Iterable<{NUMERIC}>",
    ("kotlin.collections", "sum"): rf"Iterable<(?:{NUMERIC}|U(?:Byte|Short|Int|Long))>",
    ("kotlin.sequences", "sum"): rf"Sequence<{NUMERIC}>",
}


def index(rows):
    groups = defaultdict(list)
    for row in rows:
        groups[row.key].append(row)
    return groups


def source_state(source, matches):
    if not matches:
        return "no-shape-match"
    if len(matches) > 1:
        return "ambiguous"
    if not source.body or not matches[0].body:
        return "no-comparable-body"
    return "same-body-tokens" if source.body == matches[0].body else "different-body-tokens"


def compare(stock, own):
    if len(stock) > 1 or (own and len(own) > 1):
        return "ambiguous", []
    if not stock:
        return "no-stock-shape-match", []
    if own is None:
        return "not-measured", []
    if not own:
        return "no-provider-shape-match", []
    baseline, provider = stock[0], own[0]
    if not baseline.access_hex or not provider.access_hex:
        return "method-not-in-metadata-owner", []
    fields = ("facade", "jvm_name", "descriptor", "generic_signature", "visibility", "inline",
              "inline_only", "receiver", "arguments", "result")
    changes = [key for key in fields if getattr(baseline, key) != getattr(provider, key)]
    # Compare public/private/protected/static. Stock may have a separate final package part.
    if (int(baseline.access_hex, 16) ^ int(provider.access_hex, 16)) & 0xF:
        changes.append("access_or_static")
    return ("different-fields" if changes else "equal-selected-fields"), changes


def category(row, state, stock, differences):
    if row.visibility != "public" or re.search(r"\bInlineOnly\b", row.modifiers):
        return "inline-only-or-nonpublic", "source modifiers or enclosing visibility"
    if len(stock) == 1 and (stock[0].private or stock[0].inline_only == "true"):
        return "inline-only-or-nonpublic", "stock producer member"
    if row.path == "jvm/kotlin/collections/IterableEmptinessCompatibility.kt" and row.name in (
            "isEmpty", "isNotEmpty") and not stock:
        return "unsupported-in-stock", "project compatibility extension (PR #27611)"
    if row.path == "jvm/kotlin/Enum.kt" and row.name in {"enumValues", "enumValueOf"}:
        return "compiler-prerequisite", "compiler-expanded enum intrinsic"
    if row.path == "jvm/kotlin/reflect/full/IllegalPropertyDelegateAccessException.kt":
        return "platform-specific", "java.lang.IllegalAccessException constructor"
    if row.package in {"kotlin.jvm", "kotlin.io.path", "kotlin.system", "kotlin.io"}:
        return "platform-specific", "JVM mappings or host I/O"
    if row.kind == "typealias" and row.result.startswith("java . "):
        return "platform-specific", "JDK typealias"
    if differences:
        return "producer-abi-prerequisite", "review " + ", ".join(differences)
    pattern = SHARED.get((row.package, row.name))
    if (pattern and row.kind == "fun" and not row.owner and not row.argument_key
            and re.fullmatch(pattern, row.receiver_key) and state == "same-body-tokens"):
        return "same-pure-contract", "numeric aggregate with matching implementation tokens"
    return "needs-review", state


def location(row):
    return {
        "path": row.path, "line": int(row.line), "signature": row.signature,
        "body_tokens_sha256": hashlib.sha256(row.body.encode()).hexdigest() if row.body else None,
    }


def inventory(selected, declarations, baseline, provider):
    native = index(row for row in declarations if not row.path.startswith("jvm/"))
    stock = index(baseline)
    own = index(provider) if provider is not None else None
    result = []
    jvm = [row for row in declarations if row.path.startswith("jvm/")]
    for row in sorted(jvm, key=lambda r: (r.path, int(r.line), r.key)):
        matches = native[row.key]
        state = source_state(row, matches)
        methods = stock[row.key]
        peers = own[row.key] if own is not None else None
        comparison, changes = compare(methods, peers)
        group, reason = category(row, state, methods, changes)
        result.append({
            **location(row), "package": row.package, "owner": row.owner, "kind": row.kind, "name": row.name,
            "receiver_key": row.receiver_key, "argument_key": row.argument_key,
            "source_comparison": state, "native": [location(x) for x in matches],
            "same_signature_tokens": row.signature == matches[0].signature if len(matches) == 1 else None,
            "stock": [x._asdict() for x in sorted(methods)],
            "provider": [x._asdict() for x in sorted(peers)] if peers is not None else None,
            "method_comparison": comparison, "differing_fields": changes,
            "category": group, "reason": reason,
        })
    missing = selected.keys() - {row["path"] for row in result}
    if missing:
        raise ValueError(f"No declarations for: {sorted(missing)}")
    return result


def report(jars, provider):
    manifest_path = STDLIB / "jvm/manifest.json"
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    selected = candidates(manifest)
    inputs, hashes = source_input(selected)
    artifacts = {jar.name: digest(jar) for jar in jars}
    provider_hash = digest(provider) if provider else None
    rows = inventory(selected, *extract(jars, inputs, provider))
    common = set(manifest["commonSources"])
    tagged = {row["path"] for row in manifest["declarations"] if row.get("commonSource")}
    return {
        "schema": 1,
        "kotlin_version": "2.4.20",
        "toolchain_sha256": artifacts,
        "provider_sha256": provider_hash,
        "manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
        "source_sha256": hashes,
        "manifest_entries": selected,
        "known_owners": {path: {"pr": f"{PROJECT}/pull/{pr}", "common_source": path in common,
                                "tagged_declaration": path in tagged} for path, pr in OWNER_PRS.items()},
        "counts": {
            "manifest_declarations": len(manifest["declarations"]),
            "common_sources": len(common),
            "common_source_declarations": sum(bool(d.get("commonSource")) for d in manifest["declarations"]),
            "non_common_kotlin_files": len(selected),
            "declarations": len(rows),
            **{key: Counter(row[key] for row in rows)
               for key in ("category", "source_comparison", "method_comparison", "kind")},
        },
        "rows": rows,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kotlin-home", type=Path, help="Kotlin 2.4.20 distribution (defaults to kotlinc on PATH)")
    parser.add_argument("--provider", type=Path, help="Optional own-only JVM stdlib JAR to compare with stock")
    parser.add_argument("--output", type=Path, required=True, help="Write the JSON report here")
    options = parser.parse_args()
    result = report(toolchain(options.kotlin_home), options.provider)
    options.output.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(result["counts"], indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
