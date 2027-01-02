#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func dexClasspathPartitionPreservesOrderedFilesAndDirectories() throws {
        try withWorkspace { root in
            let fm = FileManager.default
            let platform = root.appendingPathComponent("android.jar")
            let first = root.appendingPathComponent("first.jar")
            let second = root.appendingPathComponent("second.jar")
            let directory = root.appendingPathComponent("classes")
            for file in [platform, first, second] { try Data().write(to: file) }
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let linkedFile = root.appendingPathComponent("file-link.jar")
            let linkedDirectory = root.appendingPathComponent("directory-link")
            let dangling = root.appendingPathComponent("dangling.jar")
            let missing = root.appendingPathComponent("missing.jar")
            try fm.createSymbolicLink(at: linkedFile, withDestinationURL: first)
            try fm.createSymbolicLink(at: linkedDirectory, withDestinationURL: directory)
            try fm.createSymbolicLink(at: dangling, withDestinationURL: missing)
            let entries = [directory.path, first.path, platform.path,
                           directory.path + "/../second.jar", missing.path,
                           linkedFile.path, linkedDirectory.path, dangling.path,
                           first.path, directory.path]
            let partition = AndroidPackaging.dexInputPartition(entries, androidJarPath: directory.path + "/../android.jar")
            #expect(partition.programInputs == [first, second, linkedFile, first].map { $0.standardizedFileURL.path })
            #expect(partition.classpathEntries == [directory, linkedDirectory, directory].map { $0.standardizedFileURL.path })
        }
    }

    @Test
    func nativeLibraryStagingRejectsSymlinksAndEscapes() throws {
        try withWorkspace { root in
            let fm = FileManager.default
            let jni = root.appendingPathComponent("jni")
            let abi = jni.appendingPathComponent("arm64-v8a")
            let sibling = root.appendingPathComponent("jni-other")
            for directory in [abi, sibling] {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let regular = abi.appendingPathComponent("libfoo.so")
            let outside = sibling.appendingPathComponent("outside.so")
            try Data([1, 2, 3]).write(to: regular)
            try Data([9]).write(to: outside)
            try Data([4]).write(to: abi.appendingPathComponent("readme.txt"))

            let staging = root.appendingPathComponent("stage")
            // A legitimate alias of an ancestor is not a symlink of the
            // library root or its entries. Also exercise both spellings
            // returned by Foundation/POSIX for the macOS temporary ancestor.
            let ancestorAlias = root.appendingPathComponent("ancestor-alias")
            try fm.createSymbolicLink(at: ancestorAlias, withDestinationURL: root)
            let aliasedRoot = ancestorAlias.appendingPathComponent("jni")
            let canonical = try #require(CompilerFileSystem.canonicalExistingURL(jni))
            let standardized = jni.resolvingSymlinksInPath().standardizedFileURL
            let entries = try AndroidPackaging.stageNativeLibraries(
                from: [jni, aliasedRoot, canonical, standardized], into: staging
            )
            #expect(entries == ["lib/arm64-v8a/libfoo.so"])
            #expect(try Data(contentsOf: staging.appendingPathComponent("lib/arm64-v8a/libfoo.so")) == Data([1, 2, 3]))

            // Even a symlink whose target is within the root is an entry
            // symlink, not a harmless spelling of an ancestor.
            let inside = abi.appendingPathComponent("libinside.so")
            try fm.createSymbolicLink(at: inside, withDestinationURL: regular)
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [aliasedRoot], into: root.appendingPathComponent("rejected-inside"))
            }
            try fm.removeItem(at: inside)
            try fm.createSymbolicLink(at: inside, withDestinationURL: abi.appendingPathComponent("missing.so"))
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: root.appendingPathComponent("rejected-dangling-entry"))
            }
            try fm.removeItem(at: inside)

            // A sibling shares the root-name prefix but is not a descendant.
            let link = abi.appendingPathComponent("escape.so")
            try fm.createSymbolicLink(at: link, withDestinationURL: outside)
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: root.appendingPathComponent("rejected"))
            }
            try fm.removeItem(at: link)
            try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "../../jni-other/outside.so")
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: root.appendingPathComponent("rejected-relative"))
            }
            try fm.removeItem(at: link)
            let directoryLink = jni.appendingPathComponent("link-abi")
            try fm.createSymbolicLink(at: directoryLink, withDestinationURL: sibling)
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: root.appendingPathComponent("rejected-dir"))
            }
            try fm.removeItem(at: directoryLink)

            // A directory with a library suffix is not a regular native file.
            let fake = abi.appendingPathComponent("directory.so")
            try fm.createDirectory(at: fake, withIntermediateDirectories: true)
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: root.appendingPathComponent("rejected-type"))
            }
            try fm.removeItem(at: fake)

            let linkedRoot = root.appendingPathComponent("linked-jni")
            try fm.createSymbolicLink(at: linkedRoot, withDestinationURL: jni)
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [linkedRoot], into: root.appendingPathComponent("rejected-root"))
            }

            // Destination symlinks must not redirect a copy outside staging.
            let target = root.appendingPathComponent("target")
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: target.appendingPathComponent("lib"), withDestinationURL: sibling)
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: target)
            }
            #expect(try fm.contentsOfDirectory(atPath: sibling.path) == ["outside.so"])
            #expect(try Data(contentsOf: outside) == Data([9]))

            let dangling = root.appendingPathComponent("dangling")
            try fm.createDirectory(at: dangling.appendingPathComponent("lib/arm64-v8a"), withIntermediateDirectories: true)
            try fm.createSymbolicLink(
                at: dangling.appendingPathComponent("lib/arm64-v8a/libfoo.so"),
                withDestinationURL: sibling.appendingPathComponent("never-created.so")
            )
            #expect(throws: AndroidPackagingError.self) {
                try AndroidPackaging.stageNativeLibraries(from: [jni], into: dangling)
            }
            #expect(!fm.fileExists(atPath: sibling.appendingPathComponent("never-created.so").path))
        }
    }

    @Test(arguments: [false, true])
    func apkCompilesAgainstResourceIDsFromItsOwnLink(withLibrary: Bool) throws {
        try withWorkspace { root in
            let fileManager = FileManager.default
            let tools = root.appendingPathComponent("build-tools/36.1.0", isDirectory: true)
            let platform = root.appendingPathComponent("platforms/android-36.1", isDirectory: true)
            let res = root.appendingPathComponent("res", isDirectory: true)
            for directory in [tools, platform, res] {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try writeFakeAndroidJar(to: platform.appendingPathComponent("android.jar"), root: root)
            func writeTool(_ name: String, _ body: String) throws {
                let path = tools.appendingPathComponent(name)
                try ("#!/bin/sh\nset -eu\n" + body + "\n").write(to: path, atomically: true, encoding: .utf8)
                try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path.path)
            }
            try writeTool("aapt2", #"""
                operation=$1; shift
                if [ "$operation" = link ]; then
                    printf '%s\n' "$@" > "$(dirname "$0")/link-args.txt"
                fi
                while [ "$#" -gt 0 ]; do
                    case "$1" in
                        -o) output=$2; shift ;;
                        --manifest) manifest=$2; shift ;;
                        --java) generated=$2; shift ;;
                        --extra-packages) extra=$2; shift ;;
                    esac
                    shift
                done
                if [ "$operation" = compile ]; then
                    : > "$output"
                    exit 0
                fi
                marker="$(dirname "$0")/linked"
                test ! -e "$marker"
                touch "$marker"
                zip -q -j "$output" "$manifest"
                mkdir -p "$generated/app"
                cat > "$generated/app/R.java" <<'EOF'
                package app;
                public final class R {
                    public static final class layout {
                        public static final int counter = 0x7f020000;
                    }
                }
                EOF
                if [ "${extra:-}" = lib.widget ]; then
                    mkdir -p "$generated/lib/widget"
                    cat > "$generated/lib/widget/R.java" <<'EOF'
                    package lib.widget;
                    public final class R {
                        public static final class string {
                            public static final int lib_title = 0x7f010001;
                        }
                    }
                EOF
                fi
                """#)
            try writeTool("d8", #"""
                for arg do
                    if [ "$arg" = --output ]; then
                        output_next=1
                    elif [ "${output_next:-0}" = 1 ]; then
                        output=$arg
                        output_next=0
                    fi
                    case "$arg" in
                        */classes.jar)
                            if [ ! -f "$(dirname "$0")/program.jar" ]; then
                                cp "$arg" "$(dirname "$0")/program.jar"
                            fi ;;
                        */java-classes.jar) cp "$arg" "$(dirname "$0")/java-classes.jar" ;;
                    esac
                done
                printf 'test dex' > "$output/classes.dex"
                """#)
            try writeTool("apksigner", #"""
                for arg do
                    if [ "$arg" = --out ]; then
                        output_next=1
                    elif [ "${output_next:-0}" = 1 ]; then
                        output=$arg
                        output_next=0
                    fi
                    last=$arg
                done
                cp "$last" "$output"
                """#)
            let manifest = root.appendingPathComponent("AndroidManifest.xml")
            let keystore = root.appendingPathComponent("debug.keystore")
            let input = root.appendingPathComponent("probe.kt")
            let output = root.appendingPathComponent("app.apk")
            try Data("<manifest package=\"app\"/>".utf8).write(to: manifest)
            try Data().write(to: keystore)
            var android = AndroidOptions(
                sdkPath: root.path, manifestPath: manifest.path, resourcePath: res.path, keystorePath: keystore.path
            )
            if withLibrary {
                let library = root.appendingPathComponent("library")
                let values = library.appendingPathComponent("res/values")
                try fileManager.createDirectory(at: values, withIntermediateDirectories: true)
                try Data("<manifest package=\"lib.widget\"/>".utf8).write(to: library.appendingPathComponent("AndroidManifest.xml"))
                try Data("<resources><string name=\"lib_title\">Library</string></resources>".utf8)
                    .write(to: values.appendingPathComponent("strings.xml"))
                let aar = root.appendingPathComponent("widget.aar")
                let archived = try jvmTool("jar", ["cfM", aar.path, "-C", library.path, "."], root: root)
                try #require(archived.exitCode == 0, "\(archived.stderr)")
                android.libraries = [aar.path]
                let bridge = root.appendingPathComponent("Bridge.java")
                try Data("package app; public final class Bridge { public static int id() { return lib.widget.R.string.lib_title; } }".utf8)
                    .write(to: bridge)
                android.javaSources = [bridge.path]
                try Data("""
                    package app
                    import lib.widget.R as LibR
                    fun main() {
                        println(R.layout.counter)
                        println(LibR.string.lib_title)
                        println(Bridge.id())
                    }
                    """.utf8).write(to: input)
            } else {
                try Data("package app\nfun main() { println(R.layout.counter) }\n".utf8).write(to: input)
            }
            let options = CompilerOptions(
                moduleName: "ResourceApp", inputs: [input.path], outputPath: output.path, emit: .apk,
                target: .hostDefault(), android: android
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
            let link = try String(contentsOf: tools.appendingPathComponent("link-args.txt"), encoding: .utf8)
                .split(separator: "\n").map(String.init)
            // Without library overlays the app archive is the positional base
            // input, immediately before the generated-R output option.
            if withLibrary {
                #expect(zip(link, link.dropFirst()).contains { $0 == ("--extra-packages", "lib.widget") })
                #expect(link.contains("-R"))
            } else {
                #expect(!link.contains("-R"))
            }
            let resourceIndex = try #require(link.firstIndex { $0.hasSuffix("/res.zip") })
            #expect(resourceIndex + 1 < link.count && link[resourceIndex + 1] == "--java")
            let apk = try ZipArchive(data: Data(contentsOf: output))
            #expect(Set(apk.entries.map(\.name)) == ["AndroidManifest.xml", "classes.dex"])
            let program = tools.appendingPathComponent("program.jar")
            let jar = try ZipArchive(data: Data(contentsOf: program))
            #expect(jar.entries.filter { $0.name == "app/R$layout.class" }.count == 1)
            if withLibrary {
                for name in ["app/R.class", "lib/widget/R.class", "lib/widget/R$string.class"] {
                    #expect(jar.entries.filter { $0.name == name }.count == 1)
                }
                let javaClasses = tools.appendingPathComponent("java-classes.jar")
                let execution = try java(["-cp", program.path + ":" + javaClasses.path, "app.ProbeKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "2130837504\n2130771969\n2130771969\n")
            } else {
                let execution = try java(["-cp", program.path, "app.ProbeKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "2130837504\n")
            }
        }
    }
}
#endif
