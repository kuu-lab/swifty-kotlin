# Kotlin/Native 2.4.21 callable signature fixture

`callables.klib` contains a generic class with a constructor and a dispatch member,
and a suspend extension with two context parameters and a string vararg.

Regenerate from the repository root with the official Kotlin/Native 2.4.21
macOS arm64 distribution documented in the [parent README](../README.md).

```sh
KOTLIN_NATIVE_DIR=/path/to/kotlin-native-prebuilt-macos-aarch64-2.4.21
fixture=Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/CallableSignatures
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture/CallableSignatures.kt" \
  -produce library -module-name klibcallables \
  -Xklib-relative-path-base="$fixture" -o "$fixture/callables"
```

The fixture SHA-256 is `b53a9d4c4610b36f894fa269d434fdb2d74aac093cc3cb5307829e13d07979b7`.
