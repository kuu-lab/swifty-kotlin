# KLIB type operators

The fixture uses Kotlin/Native 2.4.21 for macos_arm64. The compiler
serializes the producer's null-check equivalent as a CAST. The fixture
replaces that one `IrTypeOperator` tag with `IMPLICIT_NOTNULL` to cover the
importer's null assertion route. The operand and both type indices are
identical. Kotlin/JVM can run the producer and consumer together as a
reference.

Regenerate from the repository root with `KOTLIN_NATIVE_DIR` pointing to
the Kotlin/Native distribution:

```sh
fixture="$PWD/Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/TypeOperators"
scratch=$(mktemp -d)
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture/TypeOperators.kt" \
  -target macos_arm64 -produce library -module-name klibtypeops \
  "-Xklib-relative-path-base=$fixture" -o "$scratch/type-operators"
python3 - "$scratch/type-operators.klib" "$fixture/type-operators.klib" <<'PY'
from sys import argv
from zipfile import ZipFile

cast = bytes.fromhex("72 1c 08 01 10 02 1a 16 10 04 20 88 04 42 0f 08 80 14")
null_assert = cast[:3] + bytes([3]) + cast[4:]
with ZipFile(argv[1]) as original, ZipFile(argv[2], "w") as fixture:
    for entry in original.infolist():
        content = original.read(entry)
        if entry.filename == "default/ir/bodies.knb":
            assert content.count(cast) == 1
            content = content.replace(cast, null_assert)
        fixture.writestr(entry, content)
PY
```
