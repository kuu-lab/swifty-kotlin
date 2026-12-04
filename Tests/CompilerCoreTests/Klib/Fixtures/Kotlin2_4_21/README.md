# Kotlin/Native 2.4.21 fixtures

`basics.klib` is compiled from `Basics.kt`, `CrossFile.kt`, and
`ManyDefaults.kt` with the official Kotlin/Native 2.4.21 compiler for
`macos_arm64`. It contains ABI 2.4.0, metadata 2.4.0, and IR signature
versions 1 and 2.

The fixture covers dependent defaults, constructor/member/extension defaults,
empty and populated varargs, 31-parameter virtual defaults, explicit super calls, visibility,
generics, cross-file overloaded calls, and lossless UTF-16 string constants.
The Swift tests consume the checked-in binary; Kotlin/Native is not required
to run them.

The 50-line expected output in `KlibLatestBasicsExecutionTests` was also
compared with the official Kotlin/JVM 2.4.21 compiler, using these producer
sources and the consumer embedded in that test. KSwiftK's O0/O2 executions
consume the Native KLIB above.

Regenerate from the repository root:

```sh
KOTLIN_NATIVE_DIR=/path/to/kotlin-native-prebuilt-macos-aarch64-2.4.21
"$KOTLIN_NATIVE_DIR/bin/konanc" -version
"$KOTLIN_NATIVE_DIR/bin/konanc" \
  Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/Basics.kt \
  Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/CrossFile.kt \
  Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/ManyDefaults.kt \
  -produce library -module-name kliblatest \
  -Xklib-relative-path-base=Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21 \
  -o Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/basics
```

Compiler distribution: [Kotlin 2.4.21 release](https://github.com/JetBrains/kotlin/releases/tag/v2.4.21).
The downloaded `kotlin-native-prebuilt-macos-aarch64-2.4.21.tar.gz` was checked
against its published SHA-256:
`bf4edb526d91e17d0862102f69250525d788e79011f86c2c64362749adf260ae`.

Fixture SHA-256:
`7f3e2e68455a97f91bad7d555ae8bc397bbbc2dbde24c1557498d6caf30cd562`.

## Try, catch, and finally

`try-catch-finally.klib` is compiled from `TryCatchFinally.kt` with the same
producer and target. `KlibTryCatchFinallyExecutionTests` runs
`TryCatchFinallyConsumer.kt` against both the KLIB and the producer source
at O0 and O2. Its expected output comes from compiling the two sources with
Kotlin/JVM 2.4.21.

Regenerate from the repository root:

```sh
fixture_dir="$PWD/Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture_dir/TryCatchFinally.kt" \
  -target macos_arm64 -produce library -module-name klibexceptions \
  "-Xklib-relative-path-base=$fixture_dir" -o "$fixture_dir/try-catch-finally"
```

Fixture SHA-256:
`1bf8bbaee11dc4ddeb3e4081659d9d4f4a4dbb23fc398a702997a58402a389e6`.

## Floating-point field initializers

`floating-field-initializers.klib` contains positive and negative Float and
Double zero initializers. `KlibFloatingFieldInitializerTests` checks the
constructor imported from this KLIB.

```sh
fixture_dir="$PWD/Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture_dir/FloatingFieldInitializers.kt" \
  -target macos_arm64 -produce library -module-name klibfieldinitializers \
  "-Xklib-relative-path-base=$fixture_dir" -o "$fixture_dir/floating-field-initializers"
```

Fixture SHA-256:
`8337a270ed87cc19e019d380a7ebe72879b3049c16b82d46e8c3deda9dc8e77b`.
