# Serialized KLIB call arguments

`current.klib` uses Kotlin/Native 2.4.21 and IR ABI 2.4.0. `kotlin-2.3.21.klib`
uses Kotlin/Native 2.3.21 and IR ABI 2.3.0. Both target `macos_arm64` and contain
extension and dispatch receivers, omitted defaults on either side of the
64-bit mask boundary, and empty and populated varargs.
The older fixture stores its call arguments in the `argument_pre_2_4_0` list.

From this directory, regenerate each fixture with the specified Kotlin/Native
compiler. Set `KLIB_NAME` to `current` or `kotlin-2.3.21` for the matching compiler.

```sh
"$KOTLIN_NATIVE_DIR/bin/konanc" CallArguments.kt -target macos_arm64 \
  -produce library -module-name klibcallarguments \
  "-Xklib-relative-path-base=$PWD" -o "$KLIB_NAME"
```

The execution test uses the stdout of `CallArguments.kt` and `Consumer.kt`
compiled together with Kotlin/JVM.
