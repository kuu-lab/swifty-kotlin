# Wasm Unicode simple Char case data

The canonical Char code bridges use versioned Unicode 15.1.0 simple and
unconditional full case data, with the same single-scalar selection policy
as Native `RuntimeChar.swift`. The table is not a full-string case conversion
or a locale/context-sensitive mapping. It does not change Native/JVM runtime
data or existing Wasm full-string/locale case routes.

Input sources:

- https://www.unicode.org/Public/15.1.0/ucd/UnicodeData.txt
  SHA-256 `2fc713e6a31a87c4850a37fe2caffa4218180fadb5de86b43a143ddb4581fb86`
- https://www.unicode.org/Public/15.1.0/ucd/SpecialCasing.txt
  SHA-256 `55a477efd933a52cd27e6a9bf70265bb2d8814af31aab07767abc8eb421f27ef`

Data copyright and permission notice: [Unicode License v3](licenses/unicode-LICENSE.txt).

Reproduce the generated RuntimeABI data with:

```sh
python3 Scripts/generate_unicode_simple_case.py UnicodeData.txt SpecialCasing.txt Sources/RuntimeABI/UnicodeSimpleCaseData.swift
```

The generator uses UnicodeData fields 12/13/14 and unconditional
SpecialCasing upper/lower/title mappings. It reproduces the Native policy:
single-scalar uppercase, otherwise single-scalar titlecase, otherwise
`-1`; single-scalar lowercase or U+0130 -> U+0069, otherwise `-1`;
single-scalar titlecase or `-1`. Surrogates and invalid scalar values return
`-1` at the canonical bridge. The source-backed Char upper/lower APIs
fall back to the original UTF-16 code unit; titlecase falls back to
uppercaseChar. The separate direct upper/lower Char aliases retain this
identity fallback and leave words outside the Char domain untouched.
ASCII is emitted directly. All tables are sorted non-overlapping
range/stride/delta records; the Int32.min marker represents a `-1`
bridge result, not a mapping to a negative code point. Each table is
materialized only when the corresponding canonical helper is emitted.

The selected project JVM oracle is JDK 21 and Kotlin 2.4.20. Java Character
in OpenJDK 21.0.13.1 was probed over all 65,536 UTF-16 units with the
char overloads and all 1,114,112 code point words with the int overloads:
the three UnicodeData simple mappings matched exactly, including
supplementary and surrogate identity controls. Thus using the available
15.1.0 UCD for these tables has no observed mapping difference from the
JDK 21 (Unicode 15.0) oracle. The reconstructed public fallbacks also
matched all three Java Character mappings exactly. Existing checked-in
Lean full upper/lower tables matched the UCD unconditional full mappings
over the entire code point domain. The Native implementation uses host
Swift Unicode tables; version differences remain possible when host
versions change. This verification is a Java/UCD/source-policy and
Wasm-fragment check, not execution of the official Kotlin 2.4.20 or
Native/Wasm product compiler. Update the pinned hashes deliberately and
repeat the complete comparisons when the Unicode version changes.

Kotlin API contracts:
[uppercaseChar](https://kotlinlang.org/api/core/kotlin-stdlib/kotlin.text/uppercase-char.html),
[lowercaseChar](https://kotlinlang.org/api/core/kotlin-stdlib/kotlin.text/lowercase-char.html),
[titlecaseChar](https://kotlinlang.org/api/core/kotlin-stdlib/kotlin.text/titlecase-char.html).
