# Cross-file override diamond

`diamond.klib` contains `Defaults.kt` and `Diamond.kt` from Kotlin/Native
2.4.21. The separate `Consumer.kt` calls the override with omitted, named,
and explicit arguments. The expected stdout is `73`, `75`, `23`, and `46`,
one value per line, as produced by Kotlin/JVM 2.4.21.

Regenerate from the repository root with the Kotlin/Native 2.4.21 distribution:

```sh
fixture="$PWD/Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/OverrideDiamond"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture/Defaults.kt" "$fixture/Diamond.kt" \
  -target macos_arm64 -produce library -module-name klibdiamond \
  "-Xklib-relative-path-base=$fixture" -o "$fixture/diamond"
```
