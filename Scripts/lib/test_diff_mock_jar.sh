# Sourced by differential-runner tests after their jar/META-INF directory exists.
# The class need only be present: these fixtures mock Java execution.
printf 'Manifest-Version: 1.0\nMain-Class: HelloKt\n\n' > "$1/jar/META-INF/MANIFEST.MF"
printf mock > "$1/jar/HelloKt.class"
(cd "$1/jar" && zip -q "$1/mock.jar" META-INF/MANIFEST.MF HelloKt.class)
