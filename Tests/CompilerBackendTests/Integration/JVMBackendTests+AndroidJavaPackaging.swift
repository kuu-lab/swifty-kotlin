#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func apkPackagesMavenAndroidLibrariesWithoutGradle() throws {
        try withWorkspace { root in
            let fileManager = FileManager.default
            let tools = root.appendingPathComponent("build-tools/36.1.0", isDirectory: true)
            let platform = root.appendingPathComponent("platforms/android-36.1", isDirectory: true)
            for directory in [tools, platform] {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try writeFakeAndroidJar(to: platform.appendingPathComponent("android.jar"), root: root)

            // An AAR as published to Google Maven: classes, resources, a
            // manifest with a startup provider, and jar resources.
            let aar = root.appendingPathComponent("aar", isDirectory: true)
            let classes = root.appendingPathComponent("aar-classes", isDirectory: true)
            for directory in ["META-INF/services", "lib/widget"] {
                try fileManager.createDirectory(at: classes.appendingPathComponent(directory), withIntermediateDirectories: true)
            }
            try fileManager.createDirectory(at: aar.appendingPathComponent("res/values"), withIntermediateDirectories: true)
            let widget = root.appendingPathComponent("Widget.java")
            try "package lib.widget; public class Widget { public String name() { return \"widget\"; } }"
                .write(to: widget, atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", classes.path, widget.path], root: root)
            try "lib.widget.WidgetService\n".write(to: classes.appendingPathComponent("META-INF/services/lib.Service"), atomically: true, encoding: .utf8)
            try "license".write(to: classes.appendingPathComponent("META-INF/LICENSE.txt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("jar", ["cf", aar.appendingPathComponent("classes.jar").path, "-C", classes.path, "."], root: root)
            try "<resources><string name=\"title\">Widget</string></resources>"
                .write(to: aar.appendingPathComponent("res/values/strings.xml"), atomically: true, encoding: .utf8)
            let jni = aar.appendingPathComponent("jni/arm64-v8a", isDirectory: true)
            try fileManager.createDirectory(at: jni, withIntermediateDirectories: true)
            try String(repeating: "compressible native code ", count: 200)
                .write(to: jni.appendingPathComponent("libwidget.so"), atomically: true, encoding: .utf8)
            try """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android" package="lib.widget">
                <application>
                    <provider android:name=".WidgetProvider" android:authorities="${applicationId}.widget" />
                </application>
            </manifest>
            """.write(to: aar.appendingPathComponent("AndroidManifest.xml"), atomically: true, encoding: .utf8)
            let repository = root.appendingPathComponent("repo/org/example/widget/1.0", isDirectory: true)
            try fileManager.createDirectory(at: repository, withIntermediateDirectories: true)
            let publishedArchive = repository.appendingPathComponent("widget-1.0.aar")
            _ = try jvmTool("jar", ["cfM", publishedArchive.path, "-C", aar.path, "."], root: root)
            try """
            <project><groupId>org.example</groupId><artifactId>widget</artifactId><version>1.0</version>
            <packaging>aar</packaging></project>
            """.write(to: repository.appendingPathComponent("widget-1.0.pom"), atomically: true, encoding: .utf8)

            // Additional resource libraries exercise dependency-input order,
            // package sorting, duplicate removal, and application-package
            // exclusion in the aapt2 overlay plan.
            func publishResourceLibrary(artifact: String, package: String) throws {
                let staging = root.appendingPathComponent("\(artifact)-aar", isDirectory: true)
                try fileManager.createDirectory(
                    at: staging.appendingPathComponent("res/values"), withIntermediateDirectories: true
                )
                try "<resources><string name=\"\(artifact)\">\(artifact)</string></resources>"
                    .write(to: staging.appendingPathComponent("res/values/strings.xml"), atomically: true, encoding: .utf8)
                try """
                <manifest xmlns:android="http://schemas.android.com/apk/res/android" package="\(package)" />
                """.write(to: staging.appendingPathComponent("AndroidManifest.xml"), atomically: true, encoding: .utf8)
                let artifactRepository = root.appendingPathComponent("repo/org/example/\(artifact)/1.0", isDirectory: true)
                try fileManager.createDirectory(at: artifactRepository, withIntermediateDirectories: true)
                let archive = artifactRepository.appendingPathComponent("\(artifact)-1.0.aar")
                _ = try jvmTool("jar", ["cfM", archive.path, "-C", staging.path, "."], root: root)
                try """
                <project><groupId>org.example</groupId><artifactId>\(artifact)</artifactId><version>1.0</version>
                <packaging>aar</packaging></project>
                """.write(to: artifactRepository.appendingPathComponent("\(artifact)-1.0.pom"), atomically: true, encoding: .utf8)
            }
            try publishResourceLibrary(artifact: "zlib", package: "z.lib")
            try publishResourceLibrary(artifact: "alib", package: "a.lib")
            try publishResourceLibrary(artifact: "widgetduplicate", package: "lib.widget")
            try publishResourceLibrary(artifact: "appnamespace", package: "app")

            func writeTool(_ name: String, _ body: String) throws {
                let path = tools.appendingPathComponent(name)
                try ("#!/bin/sh\nset -eu\n" + body + "\n").write(to: path, atomically: true, encoding: .utf8)
                try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path.path)
            }
            try writeTool("aapt2", #"""
                operation=$1; shift
                tools=$(dirname "$0")
                if [ "$operation" = compile ]; then
                    while [ "$#" -gt 0 ]; do [ "$1" = -o ] && { : > "$2"; shift; }; shift; done
                    exit 0
                fi
                printf '%s\n' "$@" > "$tools/link-args.txt"
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        -o) output=$2; shift ;;
                        --manifest) manifest=$2; shift ;;
                        --java) generated=$2; shift ;;
                    esac
                    shift
                done
                cp "$manifest" "$tools/merged.xml"
                mkdir -p "$tools/m" && cp "$manifest" "$tools/m/AndroidManifest.xml"
                (cd "$tools/m" && zip -q "$output" AndroidManifest.xml)
                for package in app lib.widget; do
                    directory="$generated/$(echo "$package" | tr . /)"
                    mkdir -p "$directory"
                    if [ "$package" = app ]; then id=0x7f010000; else id=0x7f010001; fi
                    printf 'package %s; public final class R { public static final class string { public static final int title = %s; } }\n' "$package" "$id" > "$directory/R.java"
                done
                """#)
            try writeTool("d8", #"""
                printf '%s\n' "$@" > "$(dirname "$0")/d8-args.txt"
                for arg do
                    case "$arg" in
                        */classes.jar)
                            if [ ! -f "$(dirname "$0")/program.jar" ]; then
                                cp "$arg" "$(dirname "$0")/program.jar"
                            fi ;;
                    esac
                    if [ "$arg" = --output ]; then output_next=1
                    elif [ "${output_next:-0}" = 1 ]; then output=$arg; output_next=0; fi
                done
                printf 'test dex' > "$output/classes.dex"
                """#)
            try writeTool("apksigner", #"""
                for arg do
                    if [ "$arg" = --out ]; then output_next=1
                    elif [ "${output_next:-0}" = 1 ]; then output=$arg; output_next=0; fi
                    last=$arg
                done
                cp "$last" "$output"
                """#)

            let manifest = root.appendingPathComponent("AndroidManifest.xml")
            try """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android">
                <application android:label="App" />
            </manifest>
            """.write(to: manifest, atomically: true, encoding: .utf8)
            let keystore = root.appendingPathComponent("debug.keystore")
            try Data().write(to: keystore)
            let input = root.appendingPathComponent("Main.kt")
            try """
            package app
            import lib.widget.R as LibR
            fun label(): String = lib.widget.Widget().name() + Bridge.mark()
            fun main() {
                println(R.string.title)
                println(LibR.string.title)
            }
            """
                .write(to: input, atomically: true, encoding: .utf8)
            // A Java source using kotlin.* needs the runtime jar before Sema,
            // even when no earlier compilation installed its provider.
            let bridge = root.appendingPathComponent("Bridge.java")
            try "package app; public final class Bridge { public static String mark() { return kotlin.Unit.INSTANCE.toString() + lib.widget.R.string.title; } }"
                .write(to: bridge, atomically: true, encoding: .utf8)
            AndroidBuildInputs.runtimeJarProvider = nil
            let output = root.appendingPathComponent("app.apk")
            let selectedDependency = "org.example:widget:1.0"
            let appResources = root.appendingPathComponent("app-res", isDirectory: true)
            try fileManager.createDirectory(
                at: appResources.appendingPathComponent("values"), withIntermediateDirectories: true
            )
            try "<resources><string name=\"app_title\">App</string></resources>"
                .write(to: appResources.appendingPathComponent("values/strings.xml"), atomically: true, encoding: .utf8)
            let cacheDirectory = root.appendingPathComponent("maven-cache").path
            var android = AndroidOptions(sdkPath: root.path, manifestPath: manifest.path, keystorePath: keystore.path)
            android.resourcePath = appResources.path
            android.dependencies = [
                "org.example:widget:1.0-rc01", selectedDependency,
                "org.example:zlib:1.0", "org.example:alib:1.0",
                "org.example:widgetduplicate:1.0", "org.example:appnamespace:1.0",
            ]
            android.mavenRepositories = [root.appendingPathComponent("repo").absoluteString]
            android.allowLocalMavenRepositories = true
            android.mavenCachePath = cacheDirectory
            android.namespace = "app"
            android.applicationID = "app.debug"
            android.targetSdk = 34
            android.debuggable = true
            android.javaSources = [bridge.path]
            let options = CompilerOptions(
                moduleName: "LibraryApp", inputs: [input.path], outputPath: output.path, emit: .apk,
                target: .hostDefault(), includeJVMRuntime: true, android: android
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics.map(\.message))")

            let link = try String(contentsOf: tools.appendingPathComponent("link-args.txt"), encoding: .utf8)
                .split(separator: "\n").map(String.init)
            #expect(link.contains("--auto-add-overlay"))
            #expect(link.contains("--debug-mode"))
            // Lean's overlay plan reverses dependency input order (dependencies
            // before dependents), places the application resources last, sorts
            // package names for stable output, removes duplicates, and excludes
            // the application package from --extra-packages.
            #expect(zip(link, link.dropFirst()).contains { $0 == ("--extra-packages", "a.lib:lib.widget:z.lib") })
            #expect(zip(link, link.dropFirst()).contains { $0 == ("--target-sdk-version", "34") })
            #expect(zip(link, link.dropFirst()).contains { $0 == ("--rename-manifest-package", "app.debug") })
            #expect(zip(link, link.dropFirst()).contains { $0.0 == "--java" && !$0.1.isEmpty })
            let resourceInputs = link.indices.compactMap { index in
                link[index] == "-R" && index + 1 < link.count
                    ? URL(fileURLWithPath: link[index + 1]).lastPathComponent
                    : nil
            }
            #expect(resourceInputs == [
                "library-res-4.zip", "library-res-3.zip", "library-res-2.zip",
                "library-res-1.zip", "library-res-0.zip", "res.zip",
            ])
            let merged = try String(contentsOf: tools.appendingPathComponent("merged.xml"), encoding: .utf8)
            #expect(merged.contains("package=\"app\""))
            #expect(merged.contains("android:name=\"lib.widget.WidgetProvider\""))
            #expect(merged.contains("android:authorities=\"app.debug.widget\""))

            let d8 = try String(contentsOf: tools.appendingPathComponent("d8-args.txt"), encoding: .utf8)
            // The AAR's classes.jar (unpacked to `aar-0/`) is a d8 program input.
            #expect(d8.split(separator: "\n").contains { $0.hasSuffix("/aar-0/classes.jar") })
            // The generated R classes are real javac output from the same
            // link invocation. Both namespaces must be present once in the
            // program jar, with distinct resource IDs visible to Kotlin.
            let program = tools.appendingPathComponent("program.jar")
            let programJar = try ZipArchive(data: Data(contentsOf: program))
            for name in ["app/R.class", "app/R$string.class", "lib/widget/R.class", "lib/widget/R$string.class"] {
                #expect(programJar.entries.filter { $0.name == name }.count == 1)
            }
            let execution = try java(["-cp", program.path, "app.MainKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "2130771968\n2130771969\n")
            let apk = try ZipArchive(data: Data(contentsOf: output))
            let names = Set(apk.entries.map(\.name))
            #expect(names.contains("classes.dex"))
            #expect(names.contains("META-INF/services/lib.Service"))
            #expect(!names.contains("META-INF/LICENSE.txt"))
            #expect(!names.contains("META-INF/MANIFEST.MF"))
            // Stored, so `android:extractNativeLibs="false"` can map it in place.
            #expect(apk.entries.first { $0.name == "lib/arm64-v8a/libwidget.so" }?.compressionMethod == 0)
            let cache = MavenRepositorySet(
                repositories: android.mavenRepositories, cacheDirectory: cacheDirectory, offline: true,
                allowLocalRepositories: true
            )
            let selected = try #require(MavenCoordinate(parsing: selectedDependency))
            let cachedArchive = try cache.require(selected, suffix: ".aar")
            #expect(try Data(contentsOf: cachedArchive) == Data(contentsOf: publishedArchive))
        }
    }

    @Test
    func generatedLibraryResourceFallbackIsLazyAndRespectsClasspathPrecedence() throws {
        try withWorkspace { root in
            // Actual javac classfiles, using different constants for explicit
            // dependency and generated fallback with the same binary name.
            func resourceClasses(package: String, id: Int, folder: String) throws -> [(String, Data)] {
                let directory = root.appendingPathComponent(folder)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let source = directory.appendingPathComponent("R.java")
                try """
                package \(package);
                public final class R {
                    public static final class string { public static final int title = \(id); }
                }
                """.write(to: source, atomically: true, encoding: .utf8)
                let compiled = try jvmTool("javac", ["--release", "8", "-d", directory.path, source.path], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                let prefix = package.replacingOccurrences(of: ".", with: "/")
                return try ["R.class", "R$string.class"].map { name in
                    let path = prefix + "/" + name
                    return (path, try Data(contentsOf: directory.appendingPathComponent(path)))
                }
            }
            let app = try resourceClasses(package: "app", id: 1, folder: "app")
            let library = try resourceClasses(package: "lib.widget", id: 2, folder: "library")
            let unused = try resourceClasses(package: "unused", id: 3, folder: "unused")
            _ = try resourceClasses(package: "shadow", id: 4, folder: "explicit")
            let shadowed = try resourceClasses(package: "shadow", id: 5, folder: "generated")
            let index = try JVMClasspathIndex.load(
                [root.appendingPathComponent("explicit").path], fallbackClassFiles: app,
                lazyFallbackClassFiles: library + unused + shadowed
            )
            let sources = SourceManager()
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "ResourceFixture", inputs: ["App.kt"], outputPath: root.appendingPathComponent("out").path,
                emit: .jvmClass, target: .hostDefault(), includeStdlib: false
            ), sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
            _ = sources.addFile(path: "App.kt", contents: Data("""
                package app
                import lib.widget.R as LibR
                import shadow.R as ExplicitR
                fun probe() = LibR.string.title + ExplicitR.string.title
                """.utf8))
            try index.inject(into: ctx)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/app/R.kt") != nil)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/lib/widget/R.kt") != nil)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/unused/R.kt") == nil)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/shadow/R.kt") != nil)
            #expect(index.fallbackClassFiles.map(\.0) == (app + library + unused).map(\.0))
            #expect(index.fallbackClassFiles.map(\.1) == (app + library + unused).map(\.1))
            guard case .int(4)? = index.classes["shadow/R$string"]?.fields.first(where: { $0.name == "title" })?.constantValue else {
                Issue.record("The explicit classpath resource constant must win over the generated fallback")
                return
            }
        }
    }

    /// `runFrontend` (analysis without codegen) also compiles Android Java
    /// sources, so it must install the runtime-jar provider the way the full
    /// pipeline does.
    @Test
    func frontendOnlyRunCompilesJavaSourcesAgainstTheRuntimeJar() throws {
        try withWorkspace { root in
            let tools = root.appendingPathComponent("build-tools/36.1.0", isDirectory: true)
            let platform = root.appendingPathComponent("platforms/android-36.1", isDirectory: true)
            for directory in [tools, platform] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try writeFakeAndroidJar(to: platform.appendingPathComponent("android.jar"), root: root)
            let d8 = tools.appendingPathComponent("d8")
            try "#!/bin/sh\nexit 0\n".write(to: d8, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d8.path)
            let bridge = root.appendingPathComponent("Bridge.java")
            try "package app; public final class Bridge { public static String mark() { return kotlin.Unit.INSTANCE.toString(); } }"
                .write(to: bridge, atomically: true, encoding: .utf8)
            let input = root.appendingPathComponent("Main.kt")
            try "package app\nfun mark(): String = Bridge.mark()\n".write(to: input, atomically: true, encoding: .utf8)
            AndroidBuildInputs.runtimeJarProvider = nil
            var android = AndroidOptions(sdkPath: root.path)
            android.javaSources = [bridge.path]
            let options = CompilerOptions(
                moduleName: "FrontendApp", inputs: [input.path], outputPath: root.appendingPathComponent("app.zip").path,
                emit: .dex, target: .hostDefault(), includeJVMRuntime: true, android: android
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runFrontend(options: options)
            let errors = result.context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "\(errors.map(\.message))")
        }
    }

    @Test
    func apkJavaResourceFilterMatchesAGPDefaults() {
        for kept in ["META-INF/services/kotlinx.coroutines.CoroutineExceptionHandler",
                     "META-INF/androidx.core_core.version", "kotlin/kotlin.kotlin_builtins", "DebugProbesKt.bin"] {
            #expect(AndroidPackaging.isPackagedJavaResource(kept), "\(kept)")
        }
        for dropped in ["META-INF/MANIFEST.MF", "META-INF/LICENSE.txt", "META-INF/app.kotlin_module",
                        "META-INF/CERT.RSA", "META-INF/maven/g/a/pom.xml", "META-INF/versions/9/x.txt",
                        "LICENSE", "a/B.class", "../escape", "dir/.hidden"] {
            #expect(!AndroidPackaging.isPackagedJavaResource(dropped), "\(dropped)")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [
        "config.properties", "a/b/c/d/e/f/data.json", "resources/LICENSE.txt",
        "pkg/Example.CLASS", "pkg/Example.class.txt", "pkg//data.txt", "a..b/resources/part..name",
        "資料/日本語/🙂.json", "cafe\u{301}/résumé.txt", "資料／file.txt", "ｌｉｃｅｎｓｅ",
        "dir/.\u{301}config", "dir/_\u{301}config", "dir/backup~\u{301}", "dir/Example.class\u{301}",
        "meta-inf/manifest.mf", "Meta-Inf/maven/g/a/pom.xml", "META-INF",
        "META-INF/Maven/g/a/pom.xml", "META-INF/maven", "META-INF/services/サービス",
        "META-INF//MANIFEST.MF", "META-INF/config.json", "META-INF/services/manifest.mf",
        "META-INF/CERT.RSA\u{301}", "META-INF/services/dir//data.txt",
    ])
    func apkJavaResourceFilterIncludes(_ path: String) {
        #expect(AndroidPackaging.isPackagedJavaResource(path))
    }

    @Test(arguments: [
        "", "/", "//", "/data.txt", "/\u{301}data.txt", "\0", "data\0.txt", "資料/🙂\0.txt",
        "./file.txt", "dir/./file.txt", "../file.txt", "dir//../file.txt", "dir/..",
        "dir/.hidden/file.txt", "dir/_private/file.txt", "dir/backup~/file.txt", "dir/file~",
        "pkg/Example.class", "資料/例.class", "license", "License.txt", "notice", "NOTICE.TXT",
        "META-INF/manifest.mf", "META-INF/index.list", "META-INF/LICENSE", "META-INF/notıce.txt",
        "META-INF/署名.Sf", "META-INF/CERT.RsA", "META-INF/CERT.dſa", "META-INF/CERT.eC",
        "META-INF/app.kotlin_module", "META-INF/app.KOTLIN_MODULE", "META-INF//app.kotlin_module",
        "META-INF/maven/g/a/pom.xml", "META-INF/proguard/rules.pro",
        "META-INF/com.android.tools/r8/rules.pro", "META-INF/versions/9/file.txt",
    ])
    func apkJavaResourceFilterExcludes(_ path: String) {
        #expect(!AndroidPackaging.isPackagedJavaResource(path))
    }

    @Test
    func apkJavaResourceFilterStagesSelectedJarEntries() throws {
        try withWorkspace { root in
            let service = "META-INF/services/app.Plugin"
            let config = "資料/é/config.json"
            let contents = Data("fixture".utf8)
            let jar = try JVMJarArchive.emit(
                className: "app/Fixture", classFile: Data(), hasMain: false,
                classes: [
                    (service, contents), (config, contents), ("META-INF/LICENSE.txt", contents),
                    ("META-INF/versions/9/config.json", contents), ("assets/", Data()),
                ]
            )
            let input = root.appendingPathComponent("fixture.jar")
            try jar.write(to: input)
            let staging = root.appendingPathComponent("apk-extra", isDirectory: true)
            let written = try AndroidPackaging.stageJavaResources(from: [input.path], into: staging)
            #expect(written == [service, config])
            for path in [service, config] {
                #expect(try Data(contentsOf: staging.appendingPathComponent(path)) == contents)
            }
        }
    }
}
#endif
