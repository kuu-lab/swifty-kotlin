# KLIB property linking fixture

`properties.klib` was built with Kotlin/Native 2.4.21 for `macos_arm64`.
Its two IR files exercise file-scoped accessor signatures. `Consumer.kt`
imports the library and exercises custom reads and writes on a top-level
property and a member property, as well as mutable and read-only extension
properties. The extension accesses the top-level property across IR files.

Regenerate from the repository root with:

```sh
fixture_dir="$PWD/Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/PropertyLink"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture_dir/Properties.kt" "$fixture_dir/Extensions.kt" \
  -target macos_arm64 -produce library -module-name klibpropertylink \
  "-Xklib-relative-path-base=$fixture_dir" -o "$fixture_dir/properties"
```

Fixture SHA-256:
`2779fdcd10b8c8889d9447465df1b8258e9c75bab4c93da6bf99fa890e68aa92`.
