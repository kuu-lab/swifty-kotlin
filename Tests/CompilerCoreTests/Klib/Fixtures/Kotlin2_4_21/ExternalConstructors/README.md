# External constructor overload fixtures

`declarations.klib` defines the overloaded constructors.
`calls.klib` calls those constructors through an explicit KLIB dependency.
The Swift regression test checks the constructor symbols emitted in KIR, including the
existing first-candidate fallback when two constructors accept the argument.

Regenerate from the repository root with Kotlin/Native 2.4.21:

```sh
fixture_dir=Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/ExternalConstructors
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture_dir/Declarations.kt" \
  -target macos_arm64 -produce library -module-name klibexternal-declarations \
  "-Xklib-relative-path-base=$fixture_dir" -o "$fixture_dir/declarations"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture_dir/Calls.kt" \
  -target macos_arm64 -produce library -module-name klibexternal-calls \
  "-Xklib-relative-path-base=$fixture_dir" -library "$fixture_dir/declarations.klib" \
  -o "$fixture_dir/calls"
```
