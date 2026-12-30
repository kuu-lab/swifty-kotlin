#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["annotated_expression_immutable_calls", "deprecatedAnnotationContracts", "deprecatedConstContracts"])
    func deprecatedAnnotationsPreserveRuntimeValues(name: String) throws {
        let mode: EmitMode = .jvmClass
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try fixtureOrDiffCaseSource(fixtures, name)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: .jvmClass, root: root)
            let app = root.appendingPathComponent(mode == .jvmJar ? "own.jar" : "own-classes")
            let result = try java(["-cp", app.path + ":" + m11Runtime(), "HelloKt"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func deprecatedAnnotationsExposeJavaAndKotlinABI() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("deprecatedAnnotationContracts.kt"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary().path
            let official = try m11Runtime()
            let app = try m22Build(root: root, sources: [("hello.kt", source)], name: "api", mode: .jvmClass, classpath: [own])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let inspector = #"""
            import java.lang.annotation.*;
            public class Inspect {
                static void check(boolean value) { if (!value) throw new AssertionError(); }
                public static void main(String[] args) throws Exception {
                    kotlin.Deprecated c = Legacy.class.getAnnotation(kotlin.Deprecated.class);
                    check(c.message().equals("class message"));
                    check(c.replaceWith().expression().equals("Fresh()"));
                    check(java.util.Arrays.equals(c.replaceWith().imports(), new String[] {"sample.Fresh", "sample.Api"}));
                    check(java.util.Set.of(kotlin.Deprecated.class.getAnnotation(Target.class).value()).equals(java.util.Set.of(ElementType.TYPE, ElementType.METHOD, ElementType.ANNOTATION_TYPE, ElementType.CONSTRUCTOR)));
                    check(kotlin.ReplaceWith.class.getAnnotation(Target.class).value().length == 0);
                    check(c.level() == kotlin.DeprecationLevel.WARNING);
                    check(kotlin.Deprecated.class.getAnnotation(Retention.class).value() == RetentionPolicy.RUNTIME);
                    check(kotlin.ReplaceWith.class.getAnnotation(Retention.class).value() == RetentionPolicy.CLASS);
                    check(HelloKt.class.getDeclaredMethod("hidden").isSynthetic());
                    check(HelloKt.class.getDeclaredMethod("hidden").getAnnotation(kotlin.Deprecated.class).level() == kotlin.DeprecationLevel.HIDDEN);
                    check(HiddenCtor.class.getDeclaredConstructor().isSynthetic());
                    check(!HiddenType.class.isSynthetic());
                    check(HiddenType.class.getAnnotation(kotlin.Deprecated.class).level() == kotlin.DeprecationLevel.HIDDEN);
                    check(HiddenAnnotationType.class.isAnnotation() && !HiddenAnnotationType.class.isSynthetic());
                    check(HelloKt.class.getDeclaredMethod("error").getAnnotation(kotlin.Deprecated.class).level() == kotlin.DeprecationLevel.ERROR);
                    check(Properties.class.getDeclaredMethod("getOld").getAnnotation(kotlin.Deprecated.class) == null);
                    check(Properties.class.getDeclaredMethod("getOld$annotations").getAnnotation(kotlin.Deprecated.class).message().equals("property"));
                    check(Properties.class.getDeclaredMethod("getGetter").getAnnotation(kotlin.Deprecated.class).message().equals("getter"));
                    check(Properties.class.getDeclaredMethod("getSetter").getAnnotation(kotlin.Deprecated.class) == null);
                    check(Properties.class.getDeclaredMethod("setSetter", int.class).getAnnotation(kotlin.Deprecated.class).message().equals("setter"));
                    System.out.println("ok");
                }
            }
            """#
            try inspector.write(to: root.appendingPathComponent("Inspect.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", app.0.path + ":" + own, "Inspect.java"], root: root)
            for runtime in [own, official] {
                let result = try java(["-cp", root.path + ":" + app.0.path + ":" + runtime, "Inspect"])
                #expect(result.stdout == "ok\n")
                #expect(result.stderr.isEmpty)
            }
            try "class Use { int use() { return HelloKt.warning() + new Properties().getOld(); } }".write(to: root.appendingPathComponent("Use.java"), atomically: true, encoding: .utf8)
            let warning = try jvmTool("javac", ["-Xlint:deprecation", "-cp", app.0.path + ":" + own, "Use.java"], root: root)
            #expect(warning.stderr.contains("warning()") && warning.stderr.contains("getOld()") && warning.stderr.contains("[deprecation]"))
            try "fun main() { println(warning()) }".write(to: root.appendingPathComponent("KotlinPositive.kt"), atomically: true, encoding: .utf8)
            let positive = try jvmTool("kotlinc", ["KotlinPositive.kt", "-cp", app.0.path + ":" + official, "-d", "kotlin-positive.jar"], root: root)
            #expect(positive.stderr.contains("deprecated") && positive.stderr.contains("warning"))
            for runtime in [own, official] {
                let result = try java(["-cp", root.appendingPathComponent("kotlin-positive.jar").path + ":" + app.0.path + ":" + runtime, "KotlinPositiveKt"])
                #expect(result.stdout == "13\n")
                #expect(result.stderr.isEmpty)
            }
            for (name, call) in [("ErrorUse", "error()"), ("HiddenUse", "hidden()")] {
                try "fun main() { println(\(call)) }".write(to: root.appendingPathComponent(name + ".kt"), atomically: true, encoding: .utf8)
                do {
                    _ = try jvmTool("kotlinc", [name + ".kt", "-cp", app.0.path + ":" + official, "-d", name + ".jar"], root: root)
                    Issue.record("Official Kotlin must reject \(call)")
                } catch CommandRunnerError.nonZeroExit(let result) {
                    if name == "ErrorUse" {
                        #expect(result.stderr.contains("deprecated") && result.stderr.contains("error"))
                    } else {
                        #expect(result.stderr.contains("Unresolved reference") || result.stderr.contains("unresolved reference"))
                        #expect(result.stderr.contains("hidden"))
                    }
                }
            }
        }
    }

    @Test
    func deprecatedConstFieldsAndAnnotationCarriersPreserveOwnersAndVisibility() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("deprecatedConstContracts.kt"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary().path
            let official = try m11Runtime()
            let app = try m22Build(root: root, sources: [("hello.kt", source)], name: "api", mode: .jvmClass, classpath: [own])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let inspector = #"""
            import java.lang.reflect.*;
            public class ConstInspect {
                static void check(Class<?> owner, String getter, String message, boolean hidden) throws Exception {
                    Method method = owner.getDeclaredMethod(getter + "$annotations");
                    if (Modifier.isPrivate(method.getModifiers()) != hidden || !Modifier.isStatic(method.getModifiers()) || !method.isSynthetic()) throw new AssertionError(owner);
                    if (!method.getAnnotation(kotlin.Deprecated.class).message().equals(message)) throw new AssertionError(message);
                    for (Method candidate : owner.getDeclaredMethods()) if (candidate.getName().equals(getter)) throw new AssertionError("const getter");
                }
                public static void main(String[] args) throws Exception {
                    check(HelloKt.class, "getTop", "top", false);
                    check(HelloKt.class, "getPrivateTop", "private-top", true);
                    check(ConstBox.Companion.class, "getValue", "class", false);
                    check(ConstBox.Companion.class, "getSecret", "private-class", true);
                    check(ConstFace.Companion.class, "getValue", "interface", false);
                    check(ConstFace.Companion.class, "getSecret", "private-interface", true);
                    check(ConstObject.class, "getValue", "object", false);
                    check(ConstObject.class, "getSecret", "private-object", true);
                    System.out.println("ok");
                }
            }
            """#
            try inspector.write(to: root.appendingPathComponent("ConstInspect.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", app.0.path + ":" + own, "ConstInspect.java"], root: root)
            for runtime in [own, official] {
                let result = try java(["-cp", root.path + ":" + app.0.path + ":" + runtime, "ConstInspect"])
                #expect(result.stdout == "ok\n")
                #expect(result.stderr.isEmpty)
            }
            let fields = [("HelloKt", ["public static final int top;", "private static final int privateTop;"]), ("ConstBox", ["public static final int value;", "private static final int secret;"]), ("ConstFace", ["public static final int value;"]), ("ConstFace$Companion", ["public static final int value;", "private static final int secret;"]), ("ConstObject", ["public static final int value;", "private static final int secret;"])]
            for (owner, declarations) in fields {
                let result = try jvmTool("javap", ["-p", "-v", "-cp", app.0.path, owner], root: root)
                for declaration in declarations {
                    let section = result.stdout.components(separatedBy: "\n\n").first { $0.contains("  " + declaration + "\n") }
                    #expect(section?.contains("Deprecated: true") == true, "\(owner).\(declaration)")
                }
            }
            try "class ConstUse { int use() { return HelloKt.top + ConstBox.value + ConstFace.value + ConstFace.Companion.value + ConstObject.value; } }".write(to: root.appendingPathComponent("ConstUse.java"), atomically: true, encoding: .utf8)
            let warning = try jvmTool("javac", ["-Xlint:deprecation", "-cp", app.0.path + ":" + own, "ConstUse.java"], root: root)
            #expect(warning.stderr.components(separatedBy: "[deprecation]").count - 1 == 5, "\(warning.stderr)")
        }
    }

    @Test(arguments: [
        "@Deprecated(12) fun old() = 1",
        "@Deprecated(\"x\", replaceWith = 12) fun old() = 1",
        "@Deprecated(\"x\", level = \"ERROR\") fun old() = 1",
        "fun old(@Deprecated(\"x\") value: Int) = value",
        "class Old { @field:Deprecated(\"x\") val value = 1 }",
        "@Deprecated(\"x\", level = DeprecationLevel.ERROR) fun old() = 1; fun main() { println(old()) }",
        "@Deprecated(\"x\", level = DeprecationLevel.HIDDEN) fun old() = 1; fun main() { println(old()) }",
    ])
    func deprecatedAnnotationsRejectInvalidArgumentsTargetsAndUses(source: String) throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass, classpath: [try ownStdlibLibrary().path])
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.severity == .error && $0.code != "KSWIFTK-JVM-0001" }, "\(result.1.map(\.message))")
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path))
        }
    }
}

extension JVMBackendTests {
    @Test
    func sinceKotlinAnnotationsEmitLikeKotlinStdlib() throws {
        let mode: EmitMode = .jvmClass
        let source = """
        @SinceKotlin("1.5")
        @DeprecatedSinceKotlin(warningSince = "1.6", errorSince = "1.8")
        fun main() { println("ok") }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let app = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let inspection = try javap(["-v", "-p", "-classpath", app.path, "HelloKt"])
            #expect(inspection.exitCode == 0, "\(inspection.stderr)")
            let invisible = inspection.stdout.components(separatedBy: "RuntimeInvisibleAnnotations:")
            #expect(invisible.count > 1, "\(inspection.stdout)")
            #expect(invisible[1].contains("kotlin.SinceKotlin("), "\(inspection.stdout)")
            #expect(invisible[1].contains("version=\"1.5\""), "\(inspection.stdout)")
            let visible = inspection.stdout.components(separatedBy: "RuntimeVisibleAnnotations:")
            #expect(visible.count > 1, "\(inspection.stdout)")
            #expect(visible.contains { $0.contains("kotlin.DeprecatedSinceKotlin(") && $0.contains("warningSince=\"1.6\"") && $0.contains("errorSince=\"1.8\"") }, "\(inspection.stdout)")
        }
    }

    @Test
    func wasExperimentalRejectsUserUsageLikeKotlinc() throws {
        let source = """
        annotation class Marker
        @WasExperimental(markerClass = [Marker::class])
        fun main() { println("ok") }
        """
        try assertJVMDiagnostics(source, code: "KSWIFTK-SEMA-0044", messageContains: "internal", severity: .error, expectedExitCode: 1, outputShouldBeAbsent: true, mode: .jvmClass)
    }

    @Test
    func sinceKotlinDeclarationsAreInjectedForConsumers() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let paths = manifest.declarations.map(\.path)
        #expect(paths.contains("kotlin/SinceKotlin.kt"))
        #expect(paths.contains("kotlin/DeprecatedSinceKotlin.kt"))
        #expect(paths.contains("kotlin/WasExperimental.kt"))
        for path in ["kotlin/SinceKotlin.kt", "kotlin/DeprecatedSinceKotlin.kt", "kotlin/WasExperimental.kt"] {
            let data = try JVMStdlibCatalog.read(path)
            #expect(String(decoding: data, as: UTF8.self).hasPrefix("package kotlin"))
        }
    }

    @Test(arguments: [false, true])
    func importedEnumEntryOptInRetainsFieldAndMarkerMetadata(officialProducer: Bool) throws {
        try withWorkspace { root in
            let markers = """
            package markers
            @RequiresOptIn(message = "experimental enum entry")
            @Retention(AnnotationRetention.BINARY)
            annotation class ExperimentalEntry
            @RequiresOptIn(level = RequiresOptIn.Level.WARNING, message = "warning enum entry")
            @Retention(AnnotationRetention.RUNTIME)
            annotation class WarningEntry
            @Retention(AnnotationRetention.BINARY)
            annotation class OrdinaryEntry
            """
            let declaration = """
            package fixture
            import markers.*
            enum class Mode {
                NOW, @ExperimentalEntry LATER, @WarningEntry WARN, @OrdinaryEntry PLAIN
            }
            """
            let runtime = try m11Runtime()
            let runtimePaths = runtime.components(separatedBy: ":")
            let provider = root.appendingPathComponent("provider.jar")
            if officialProducer {
                try markers.write(to: root.appendingPathComponent("Markers.kt"), atomically: true, encoding: .utf8)
                try declaration.write(to: root.appendingPathComponent("Declaration.kt"), atomically: true, encoding: .utf8)
                let compiled = try jvmTool("kotlinc", ["Markers.kt", "Declaration.kt", "-d", provider.path], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            } else {
                let compiled = try m22Build(
                    root: root, sources: [("Markers.kt", markers), ("Declaration.kt", declaration)],
                    name: "provider.jar", classpath: runtimePaths
                )
                try #require(compiled.1 == 0, "\(compiled.2.map(\.message))")
            }

            // The actual producer metadata is the oracle for the reader.
            let inspected = try jvmTool("javap", ["-v", "-p", "-cp", provider.path, "fixture.Mode"], root: root)
            try #require(inspected.exitCode == 0, "\(inspected.stderr)")
            let fieldSections = inspected.stdout.components(separatedBy: "\n\n")
            let errorField = try #require(fieldSections.first { $0.contains("public static final fixture.Mode LATER;") })
            let warningField = try #require(fieldSections.first { $0.contains("public static final fixture.Mode WARN;") })
            #expect(errorField.contains("RuntimeInvisibleAnnotations") && errorField.contains("markers.ExperimentalEntry"))
            #expect(warningField.contains("RuntimeVisibleAnnotations") && warningField.contains("markers.WarningEntry"))

            // Force lazy projection, including marker definitions that no
            // consuming source names, through the actual classfile reader.
            let index = try JVMClasspathIndex.load([provider.path], automaticLazyClasspathMemberLimit: 0)
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "ImportedOptInProjection", inputs: ["Consumer.kt"],
                    outputPath: root.appendingPathComponent("projection.jar").path, emit: .jvmJar, target: .hostDefault()
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            _ = ctx.sourceManager.addFile(path: "Consumer.kt", contents: Data("import fixture.Mode\nfun use() = Mode.LATER".utf8))
            try index.inject(into: ctx)
            for name in ["ExperimentalEntry", "WarningEntry"] {
                #expect(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/markers/\(name).kt") != nil)
            }
            let stubID = try #require(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/fixture/Mode.kt"))
            let stub = String(decoding: ctx.sourceManager.contents(of: stubID), as: UTF8.self)
                .replacingOccurrences(of: "`", with: "")
            #expect(stub.contains("@markers.ExperimentalEntry"))
            #expect(stub.contains("@markers.WarningEntry"))
            #expect(!stub.contains("@markers.OrdinaryEntry"))

            let classpath = runtimePaths + [provider.path]
            let bad = try compile("""
                package client
                import fixture.Mode
                import fixture.Mode.LATER
                fun qualified() = Mode.LATER
                fun imported() = LATER
                """, root: root, classpath: classpath)
            #expect(bad.0 == 1, "\(bad.1.map(\.message))")
            let errors = bad.1.filter { $0.severity == .error }
            #expect(errors.count == 2, "\(errors.map(\.message))")
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("experimental enum entry") })

            let warning = try compile("""
                import fixture.Mode
                fun read() = Mode.WARN
                """, root: root, classpath: classpath)
            #expect(warning.0 == 0, "\(warning.1.map(\.message))")
            #expect(warning.1.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning && $0.message.contains("warning enum entry")
            }.count == 1)

            try assertJVMOutputInWorkspace("""
                import fixture.Mode
                import markers.ExperimentalEntry
                @OptIn(ExperimentalEntry::class)
                fun main() { println(Mode.LATER.name); println(Mode.NOW.name); println(Mode.PLAIN.name) }
                """, root: root, expected: "LATER\nNOW\nPLAIN\n", classpath: classpath)
        }
    }

}
#endif
