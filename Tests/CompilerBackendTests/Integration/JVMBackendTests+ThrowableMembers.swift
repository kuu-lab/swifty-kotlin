#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mappedCatalogThrowablePropertyUsesPhysicalSetter(mode: EmitMode) throws {
        let source = """
        import java.lang.StackTraceElement
        class MyException : Exception("child")
        class Namesake(var stackTrace: Int)
        private var events = ""
        fun target(t: Throwable?): Throwable? { events += "R"; return t }
        fun trace(): Array<StackTraceElement> {
            events += "V"
            return arrayOf(StackTraceElement("Owner", "method", "Source.kt", 7))
        }
        fun main() {
            val t = Exception("x")
            t.stackTrace = emptyArray()
            println(t.stackTrace.size)
            val child = MyException()
            target(child)?.stackTrace = trace()
            println(child.stackTrace.size)
            target(null)?.stackTrace = trace()
            println(events)
            val own = Namesake(1)
            own.stackTrace = 2
            println(own.stackTrace)
        }
        """
        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: mode)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let app = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let result = try java(["-cp", app.path + ":" + m11Runtime(), "HelloKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "0\n1\nRVR\n2\n")
            #expect(result.stderr.isEmpty)
            let code = try javap(["-c", "-p", "-classpath", app.path, "HelloKt"])
            try #require(code.exitCode == 0, "\(code.stderr)")
            let setter = "java/lang/Throwable.setStackTrace:([Ljava/lang/StackTraceElement;)V"
            #expect(code.stdout.components(separatedBy: setter).count - 1 == 3)
            #expect(code.stdout.contains("Namesake.setStackTrace:(I)V"))
        }
    }

    @Test
    func catalogMappedMutablePropertyRequiresExactSourceAndPhysicalAuthority() throws {
        try withWorkspace { root in
            let input = root.appendingPathComponent("Property.kt")
            try """
            class Namesake(var stackTrace: Array<java.lang.StackTraceElement>)
            fun main() { Exception("x").stackTrace = emptyArray() }
            """.write(to: input, atomically: true, encoding: .utf8)
            let result = CompilerDriver().runFrontend(options: CompilerOptions(
                moduleName: "MappedProperty", inputs: [input.path], outputPath: root.appendingPathComponent("classes").path,
                emit: .jvmClass, target: .hostDefault(), includeStdlib: false
            ))
            let context = result.context
            try #require(!context.diagnostics.hasError, "\(result.diagnostics.map(\.message))")
            let builder = try JVMProgramBuilder(context: context)
            let symbols = builder.sema.symbols
            let id = try #require(symbols.lookup(fqName: ["kotlin", "Throwable", "stackTrace"].map(context.interner.intern)))
            let namesake = try #require(symbols.lookup(fqName: ["Namesake", "stackTrace"].map(context.interner.intern)))
            let file = try #require(symbols.symbol(id)?.declSite?.start.file)
            let property = try #require(builder.catalogMappedMutableProperty(for: id))
            let setter = try #require(property.setter)
            #expect(property.getter.owner == "java/lang/Throwable")
            #expect(property.getter.descriptor == "()[Ljava/lang/StackTraceElement;")
            #expect(setter.owner == "java/lang/Throwable")
            #expect(setter.descriptor == "([Ljava/lang/StackTraceElement;)V")
            #expect(builder.catalogMappedMutableProperty(for: namesake) == nil)

            context.jvmStdlibDeclarationFiles.remove(file)
            #expect(builder.catalogMappedMutableProperty(for: id) == nil)
            context.jvmStdlibDeclarationFiles.insert(file)
            let imports = try #require(context.jvmImports)
            let info = try #require(imports.hierarchyClassInfo("java/lang/Throwable"))
            context.jvmImports = JVMClasspathIndex()
            #expect(builder.catalogMappedMutableProperty(for: id) == nil)
            context.jvmImports = imports

            func matches(_ info: JVMClassInfo) -> Bool {
                JVMProgramBuilder.catalogMappedMutableAccessors(in: info, name: property.name, type: property.type) != nil
            }
            #expect(matches(info))
            var missing = info
            missing.methods.removeAll { $0.name == setter.name }
            #expect(!matches(missing))
            var wrong = missing
            wrong.methods.append(JVMForeignMethod(owner: setter.owner, name: setter.name, descriptor: "(I)V",
                parameters: [.int], result: .unit, isStatic: false, isInterface: false, isAbstract: false))
            #expect(!matches(wrong))
            var hidden = setter
            hidden.isProtected = true
            wrong.methods = missing.methods + [hidden]
            #expect(!matches(wrong))
            wrong.methods = missing.methods + [setter.withOwner("lookalike/Throwable")]
            #expect(!matches(wrong))
            wrong.methods = info.methods + [setter]
            #expect(!matches(wrong))
            wrong.methods = info.methods + [property.getter]
            #expect(!matches(wrong))
            wrong.methods = info.methods.filter { $0.name != property.getter.name }
            #expect(!matches(wrong))
            wrong.methods = missing.methods + [JVMForeignMethod(owner: setter.owner, name: setter.name,
                descriptor: setter.descriptor, parameters: setter.parameters, result: .unit,
                isStatic: true, isInterface: false, isAbstract: false)]
            #expect(!matches(wrong))
        }
    }

    @Test(arguments: [
        ("fun main() { Exception().stackTrace = arrayOf(1) }", "KSWIFTK-SEMA-0470"),
        ("fun main() { Exception().message = \"wrong\" }", "KSWIFTK-SEMA-0014"),
        ("class Namesake(val stackTrace: Int); fun main() { Namesake(1).stackTrace = 2 }", "KSWIFTK-SEMA-0014"),
    ])
    func mappedCatalogPropertyDoesNotBypassOrdinaryWriteChecks(source: String, expected: String) throws {
        try withWorkspace { root in
            let result = try compile(source, root: root)
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.code == expected })
        }
    }

    @Test
    func throwableMembersDelegateToJDK() throws {
        let mode: EmitMode = .jvmClass
        let source = """
        fun main() {
            val exception = Exception("outer", Exception("inner"))
            println(exception.cause?.message)
            println(exception.stackTrace.size > 0)
            println(Exception("localized").localizedMessage)
            println(RuntimeException().localizedMessage)

            exception.addSuppressed(Exception("suppressed"))
            println(exception.suppressed.size)
            println(exception.suppressed[0].message)
            val suppressed = exception.getSuppressed()
            println(suppressed.size)
            println(suppressed[0].message)

            val initialized = Exception("initialized")
            println(initialized.initCause(Exception("init")) === initialized)
            println(initialized.cause?.message)

            try {
                throw Exception("printed")
            } catch (throwable: Exception) {
                throwable.printStackTrace()
            }
        }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")

            let application = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", application.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "inner\ntrue\nlocalized\nnull\n1\nsuppressed\n1\nsuppressed\ntrue\ninit\n")
            let stderr = execution.stderr.replacingOccurrences(of: "\r\n", with: "\n")
            #expect(stderr.hasPrefix("java.lang.Exception: printed\n\tat "))

            let fixture = "throwableCoreMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("throwableCoreMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let own = try ownStdlibLibrary().path
            let external = root.appendingPathComponent("throwable-core.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let run = try java(["-Xverify:all", "-cp", external + ":" + own, "ThrowableCoreMetadataKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == expected)
        }
    }

    @Test
    func localizedMessageUsesOverriddenJDKGetter() throws {
        try withWorkspace { root in
            let javaClasses = root.appendingPathComponent("java-classes", isDirectory: true)
            try FileManager.default.createDirectory(at: javaClasses, withIntermediateDirectories: true)
            let javaSource = root.appendingPathComponent("LocalizedException.java")
            try """
            package dep;
            public final class LocalizedException extends RuntimeException {
                public LocalizedException(String message) { super(message); }
                @Override public String getLocalizedMessage() { return "localized"; }
            }
            """.write(to: javaSource, atomically: true, encoding: .utf8)
            let javaCompilation = try javac(["--release", "8", "-d", javaClasses.path, javaSource.path])
            #expect(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")

            try assertJVMOutputInWorkspace(
                """
            import dep.LocalizedException
            fun Throwable.localizedLabel(): String? = localizedMessage
            fun main() {
                val exception = LocalizedException("ordinary")
                println(exception.message)
                println(exception.localizedMessage)
                println(exception.localizedLabel())
            }
            """,
                root: root,
                expected: "ordinary\nlocalized\nlocalized\n",
                mode: .jvmClass,
                classpath: [javaClasses.path],
                useJarLauncher: false
            )
        }
    }

    @Test
    func localizedMessageImplicitReceiverCompilesInDexWithoutClasspath() throws {
        try withWorkspace { root in
            let tools = root.appendingPathComponent("build-tools/36.1.0", isDirectory: true)
            let platform = root.appendingPathComponent("platforms/android-36.1", isDirectory: true)
            for directory in [tools, platform] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try writeFakeAndroidJar(to: platform.appendingPathComponent("android.jar"), root: root)
            let d8 = tools.appendingPathComponent("d8")
            try """
            #!/bin/sh
            set -eu
            output=
            program_jar=
            while [ "$#" -gt 0 ]; do
                case "$1" in *.jar) program_jar=$1 ;; esac
                if [ "$1" = --output ]; then output=$2; shift; fi
                shift
            done
            printf '%s\n' "$program_jar" > "$(dirname "$0")/program-input-path.txt"
            cp "$program_jar" "$(dirname "$0")/program-input.jar"
            dex_dir="${output}.contents"
            mkdir -p "$dex_dir"
            printf 'test dex' > "$dex_dir/classes.dex"
            (cd "$dex_dir" && zip -q "$output" classes.dex)
            rm -rf "$dex_dir"
            """.write(to: d8, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d8.path)

            let input = root.appendingPathComponent("Main.kt")
            try """
            fun Throwable.label(): String? = localizedMessage
            fun main() { println(Exception("x").label()) }
            """.write(to: input, atomically: true, encoding: .utf8)
            let output = root.appendingPathComponent("app.dex")
            let options = CompilerOptions(
                moduleName: "LocalizedMessageDex", inputs: [input.path], outputPath: output.path,
                emit: .dex, target: .hostDefault(), android: AndroidOptions(sdkPath: root.path)
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            #expect(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
            #expect(FileManager.default.fileExists(atPath: output.path))
            let dex = try ZipArchive(data: Data(contentsOf: output))
            #expect(dex.entries.contains { $0.name == "classes.dex" })
            let originalProgramJar = try String(contentsOf: tools.appendingPathComponent("program-input-path.txt"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(originalProgramJar.hasSuffix("classes.jar"))
            let programJar = tools.appendingPathComponent("program-input.jar").path
            let programArchive = try ZipArchive(data: Data(contentsOf: URL(fileURLWithPath: programJar)))
            let programClasses = programArchive.entries.compactMap { entry -> String? in
                guard entry.name.hasSuffix(".class") else { return nil }
                return entry.name.dropLast(6).replacingOccurrences(of: "/", with: ".")
            }
            #expect(!programClasses.isEmpty)
            let bytecode = try javap(["-c", "-p", "-classpath", programJar] + programClasses)
            #expect(bytecode.exitCode == 0, "\(bytecode.stderr)")
            #expect(bytecode.stdout.contains("getLocalizedMessage:()Ljava/lang/String;"), "\(bytecode.stdout)")
        }
    }

}
#endif
