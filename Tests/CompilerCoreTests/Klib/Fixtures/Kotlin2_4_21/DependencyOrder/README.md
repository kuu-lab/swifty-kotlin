# Kotlin/Native 2.4.21 KLIB dependency fixture

The application test loads `top`, `base`, and `middle` in that search order.
Both `top` and `middle` read `base` during initialization, and `top` also
reads `middle`. Each initializer prints its name so the test observes the
full order and the number of times each module is initialized.

Regenerate from the repository root with the Kotlin/Native 2.4.21 distribution
recorded in the parent README.

```sh
fixture=Tests/CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/DependencyOrder
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture/Base.kt" \
  -produce library -module-name kliborder_base -Xklib-relative-path-base="$fixture" -o "$fixture/base"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture/Middle.kt" -library "$fixture/base.klib" \
  -produce library -module-name kliborder_middle -Xklib-relative-path-base="$fixture" -o "$fixture/middle"
"$KOTLIN_NATIVE_DIR/bin/konanc" "$fixture/Top.kt" -library "$fixture/base.klib" -library "$fixture/middle.klib" \
  -produce library -module-name kliborder_top -Xklib-relative-path-base="$fixture" -o "$fixture/top"
```
