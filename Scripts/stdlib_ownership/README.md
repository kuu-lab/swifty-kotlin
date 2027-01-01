# Kotlin stdlib source ownership census

Run from the repository root with Python 3.10+, JDK 21 (`java` and `javac` on PATH)
and the unpacked Kotlin 2.4.20 compiler distribution.

```sh
export PATH="$KOTLIN_HOME/bin:$PATH"
python3 -m unittest discover -s Scripts/stdlib_ownership
python3 Scripts/stdlib_ownership/census.py --output /tmp/ownership.json
python3 Scripts/stdlib_ownership/census.py --provider /path/to/own-only.jar --output /tmp/compared.json
```

Use `--kotlin-home` to select a distribution explicitly. Supply the actual producer JAR
used by the consumer test. The tool reads class bytes without loading the producer on
the Java classpath. Keep the report with the compiler, producer revision and test logs.
The report includes SHA-256 hashes of the scanned source inputs, manifest, tool JARs
and optional provider. A matching hash identifies the input, it does not establish how
the provider was built.

## Reading schema 1

* `manifest_entries` selects non-`commonSource` declarations under `kotlin/` in the
  JVM manifest, including catalog-only entries. The producer's `commonSources` and
  declaration tags are counted separately. `known_owners` records selected earlier
  migrations and the current manifest status of each. See [JVM template loading](https://github.com/kuu-lab/swifty-kotlin/pull/23418)
  and [array declaration generation](https://github.com/kuu-lab/swifty-kotlin/pull/28778)
  for prior work outside the candidate set.
* `rows` contains each named declaration, explicit constructor and constructor property.
  Kotlin PSI reads top-level and nested declarations, excluding local variables, local
  functions and anonymous initializers. Locations are relative to `Sources/CompilerCore/Stdlib`.
  For templates, `#File.kt` and the line refer to the expanded file. The small template
  reader is for analysis only. The Swift loader remains authoritative.
* `native` collects candidates from `kotlin` packages in the source tree outside `jvm/`
  and `wasm/`. It does not model target or minimal-profile selection. Match keys
  use package, enclosing type, kind, name, receiver and argument shape. Short type
  names, function arity, type parameter indices, nullable types and varargs support
  comparison across sources. Qualification, projection variance, type aliases,
  extension function types and enclosing generics may produce false matches or misses.
  The full token spelling of each source signature is retained separately.
  Matching body tokens ignore whitespace and comments. They cannot prove that names bind
  to the same declarations or that behavior agrees.
* `stock` and `provider` retain all matching Kotlin metadata function, getter and
  constructor records with the method's physical descriptor, generic Signature and
  access flags from the metadata owner. The facade name comes from multifile metadata.
  The comparison is limited to the fields in `compare`. It excludes owner placement,
  finality, bridge and default methods, property setters, fields, default arguments,
  type bounds, inherited facade resolution and the inline body. Always inspect the
  selected class files and run independent consumer tests before merging a migration.
  An empty list means no shape match, including for declarations outside that scope.
  A null provider means no JAR was supplied. Ambiguous matches remain visible.

## Triage

The `category` and `reason` fields prioritize manual review for
[issue #22933](https://github.com/kuu-lab/swifty-kotlin/issues/22933).
Nonpublic and InlineOnly surfaces take precedence. Unsupported-in-stock applies to the
two explicit [Iterable compatibility extensions](https://github.com/kuu-lab/swifty-kotlin/pull/27611).
Known platform APIs and compiler intrinsics stay separate. A provider field difference
needs ABI review before sharing and can be an intentional representation difference.
The pure-contract group is limited to reviewed numeric overload families with matching
body tokens. Other rows stay in `needs-review`, including cases with no metadata match.
Keep the original source, catalog and producer roles distinct when investigating them.

```sh
jq '.counts' /tmp/compared.json
jq '.rows[] | select(.category == "same-pure-contract") |
    [.path, .line, .name, .receiver_key, .method_comparison]' /tmp/compared.json
```
