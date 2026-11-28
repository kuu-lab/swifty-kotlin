# Imported Compose multi-mask fixture

`Panel.class` and `PanelKt.class` are generated from `Panel.kt` with Kotlin/JVM
compiler 2.4.21 and its bundled Compose compiler plugin (the plugin version is
pinned by the Kotlin 2.4.21 distribution), using Compose Runtime 1.12.1 for
compilation and JDK 17. The fixture test supplies runtime stubs for the
generated calls.

From the repository root, set `KOTLIN_HOME` to the `libexec` directory of the
Kotlin 2.4.21 installation and `JAVA_HOME` to JDK 17, then run:

```sh
set -eu
OUTPUT="$(mktemp -d)"
trap 'rm -rf "$OUTPUT"' EXIT
RUNTIME_VERSION=1.12.1
curl -fsSL \
  "https://dl.google.com/dl/android/maven2/androidx/compose/runtime/runtime-desktop/$RUNTIME_VERSION/runtime-desktop-$RUNTIME_VERSION.jar" \
  -o "$OUTPUT/runtime-desktop.jar"
"$KOTLIN_HOME/bin/kotlinc" -version
"$KOTLIN_HOME/bin/kotlinc" \
  -Xplugin="$KOTLIN_HOME/lib/compose-compiler-plugin.jar" \
  -P plugin:androidx.compose.compiler.plugins.kotlin:sourceInformation=false \
  -P plugin:androidx.compose.compiler.plugins.kotlin:traceMarkersEnabled=false \
  -cp "$OUTPUT/runtime-desktop.jar" \
  Tests/CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/Panel.kt \
  -d "$OUTPUT"
cp "$OUTPUT/fixture/Panel.class" Tests/CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/Panel.class
cp "$OUTPUT/fixture/PanelKt.class" Tests/CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/PanelKt.class
```
