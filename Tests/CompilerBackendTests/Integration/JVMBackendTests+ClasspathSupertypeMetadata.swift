#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func classpathKotlinSupertypeKeepsMetadataArguments() throws {
        try withWorkspace { root in
            let fixture = root.appendingPathComponent("Fixture.kt")
            try """
                package fixture

                abstract class JsonArrayLike : List<String> {
                    abstract class Nested<T : CharSequence> : List<T>
                }
                """.write(to: fixture, atomically: true, encoding: .utf8)
            let kotlinc = try jvmTool("kotlinc", ["Fixture.kt", "-d", "fixture.jar"], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")

            // The java.util import makes the JDK image reader pull java/util/*
            // into the classpath index, so java/util/List is visible.
            let consumer = """
                import fixture.JsonArrayLike
                import java.util.Objects

                fun probe(v: JsonArrayLike) {
                    v.forEach { println(it.length) }
                    println(Objects.requireNonNull("x"))
                }

                fun nestedProbe(v: JsonArrayLike.Nested<String>) {
                    v.forEach { println(it.length) }
                }
                """
            let (_, exitCode, diagnostics) = try m22Build(
                root: root,
                sources: [("Consumer.kt", consumer)],
                name: "consumer.jar",
                classpath: [root.appendingPathComponent("fixture.jar").path]
            )
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
        }
    }

    @Test
    func classpathKotlinSupertypePreservesArgumentNullability() throws {
        try withWorkspace { root in
            let fixture = root.appendingPathComponent("NullableItems.kt")
            try """
                package fixture

                abstract class NullableItems : List<String?>
                """.write(to: fixture, atomically: true, encoding: .utf8)
            let kotlinc = try jvmTool("kotlinc", ["NullableItems.kt", "-d", "nullable.jar"], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")
            let classpath = [root.appendingPathComponent("nullable.jar").path]

            let unguarded = """
                import fixture.NullableItems
                import java.util.Objects

                fun probe(v: NullableItems) {
                    v.forEach { println(it.length) }
                    println(Objects.requireNonNull("x"))
                }
                """
            let (_, unguardedExit, unguardedDiagnostics) = try m22Build(
                root: root,
                sources: [("Unguarded.kt", unguarded)],
                name: "unguarded.jar",
                classpath: classpath
            )
            #expect(unguardedExit != 0)
            #expect(unguardedDiagnostics.contains { $0.message.contains("nullable receiver") })

            let safe = """
                import fixture.NullableItems
                import java.util.Objects

                fun probe(v: NullableItems) {
                    v.forEach { println(it?.length) }
                    println(Objects.requireNonNull("x"))
                }
                """
            let (_, safeExit, safeDiagnostics) = try m22Build(
                root: root,
                sources: [("Safe.kt", safe)],
                name: "safe.jar",
                classpath: classpath
            )
            try #require(safeExit == 0, "\(safeDiagnostics.map(\.message))")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathSupertypeKeepsSignatureArguments() throws {
        try withWorkspace { root in
            let fixture = root.appendingPathComponent("StringList.java")
            try """
                package fixture;
                public abstract class StringList implements java.util.List<String> {
                }
                """.write(to: fixture, atomically: true, encoding: .utf8)
            try """
                package fixture;
                public class BoundedList<T extends Comparable<T>> extends java.util.ArrayList<String> {
                }
                """.write(to: root.appendingPathComponent("BoundedList.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            let javac = try jvmTool("javac", ["-d", classes.path, "StringList.java", "BoundedList.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let artifact = root.appendingPathComponent("stringlist.jar")
            let packaged = try jvmTool("jar", ["cf", artifact.path, "-C", classes.path, "."], root: root)
            try #require(packaged.exitCode == 0, "\(packaged.stderr)")

            // The java.util import makes the JDK image reader pull java/util/*
            // into the classpath index, so java/util/List is visible.
            let consumer = """
                import fixture.StringList
                import fixture.BoundedList
                import java.util.Objects

                fun probe(v: StringList) {
                    v.forEach { println(it.length) }
                    println(Objects.requireNonNull("x"))
                }

                fun bounded(v: BoundedList<String>) {
                    val items: List<String> = v
                    items.forEach { println(it.length) }
                }
                """
            let (_, exitCode, diagnostics) = try m22Build(
                root: root,
                sources: [("Consumer.kt", consumer)],
                name: "consumer.jar",
                classpath: [artifact.path]
            )
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
        }
    }

    @Test
    func projectedSourceSuperclassKeepsExactJavaArgumentsWithoutRawJDKParent() throws {
        try withWorkspace { root in
            let javaSources = [
                "BaseList.java": "package fixture; public class BaseList extends java.util.ArrayList<String> { public BaseList() { add(\"base\"); } }",
                "GenericBase.java": "package fixture; public class GenericBase<T> extends java.util.ArrayList<T> { public GenericBase(T value) { add(value); } }",
                "RawBase.java": "package fixture; public class RawBase extends java.util.ArrayList {}",
                "Bridge.java": "package fixture; public class Bridge extends BaseList {}",
                "MissingParent.java": "package fixture; public class MissingParent {}",
                "MissingChild.java": "package fixture; public class MissingChild extends MissingParent {}",
            ]
            for (name, text) in javaSources {
                try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let deps = root.appendingPathComponent("deps")
            _ = try jvmTool("javac", ["--release", "8", "-d", deps.path] + javaSources.keys.sorted(), root: root)
            try FileManager.default.removeItem(at: deps.appendingPathComponent("fixture/MissingParent.class"))
            let source = """
                import fixture.BaseList
                import fixture.GenericBase
                class Child : BaseList() { fun viaSuper(): String = super[0] }
                class GenericChild : GenericBase<String>("generic") { fun viaSuper(): String = super[0] }
                fun main() {
                    println(Child().viaSuper())
                    println(GenericChild().viaSuper())
                    println(BaseList()[0])
                    println(GenericBase(7)[0])
                }
                """
            let arrayList = "java/util/ArrayList"
            // Exercise eager and lazy projections with no raw JDK classfiles.
            // Include malformed projected cycles without changing raw classfiles.
            for (lazy, cycle) in [(false, nil), (true, nil), (false, "fixture/BaseList"), (true, "fixture/Bridge")] as [(Bool, String?)] {
                let sources = SourceManager()
                _ = sources.addFile(path: "hello.kt", contents: Data(("import fixture.RawBase\nimport fixture.MissingChild\nimport fixture.Bridge\n" + source).utf8), origin: .user)
                let context = CompilationContext(
                    options: CompilerOptions(moduleName: "Projection", inputs: ["hello.kt"], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault()),
                    sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner()
                )
                let jdk = try JVMJDKClasspath.prepare(for: context)
                let required = try JVMStdlibCatalog.manifest().requiredLazyClassNames ?? []
                let index = try JVMClasspathIndex.load(
                    [deps.path], lazilyInjecting: lazy ? [deps.path] : [], platformClassFiles: jdk.classFiles,
                    requiredLazyClassNames: jdk.requiredLazyClassNames.union(required)
                )
                context.jvmImports = index
                try JVMStdlibCatalog.injectDeclarations(into: context)
                try index.injectJDKPlatformDeclarations(into: context)
                try index.injectJDKStreamPlatformDeclarations(into: context)
                if let cycle { index.classes[arrayList]?.superclass = cycle }
                try index.inject(into: context)
                #expect(index.hierarchyClassInfo("fixture/BaseList")?.superclass == arrayList)
                #expect(index.hierarchyClassInfo(arrayList) == nil)
                #expect(index.classes["fixture/BaseList"]?.superclass == (cycle == nil ? arrayList : nil))
                #expect(index.classes["fixture/RawBase"]?.superclass == nil)
                #expect(index.classes["fixture/MissingChild"]?.superclass == nil)
                guard cycle == nil else { continue }
                #expect(index.classes["fixture/GenericBase"]?.superclass == arrayList)
                try LexPhase().run(context)
                try ParsePhase().run(context)
                try BuildASTPhase().run(context)
                try SemaPhase().run(context)
                let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
                try #require(errors.isEmpty, "\(errors.map(\.message))")
                let sema = try #require(context.sema)
                let ast = try #require(context.ast)
                let catalog = try #require(context.jvmCatalogJDKNominalFiles[arrayList])
                let selectedGets = sema.bindings.callBindings.compactMap { id, binding -> SemanticSymbol? in
                    guard case .indexedAccess = ast.arena.expr(id), let range = ast.arena.exprRange(id),
                          sources.origin(of: range.start.file) == .user else { return nil }
                    return sema.symbols.symbol(binding.chosenCallee)
                }
                #expect(selectedGets.count == 4)
                #expect(selectedGets.allSatisfy { $0.flags.contains(.operatorFunction) && $0.declSite?.start.file == catalog })
            }
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let result = try compile(source, root: root, mode: mode, classpath: [deps.path])
                try #require(result.0 == 0, "\(result.1.map(\.message))")
                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let run = try java(["-cp", artifact + ":" + deps.path + ":" + runtime, "HelloKt"])
                #expect(run.stdout == "base\ngeneric\nbase\n7\n")
            }
        }
    }

    @Test
    func classpathSupertypeDeduplicatesMappedInterfaces() throws {
        try withWorkspace { root in
            let fixture = root.appendingPathComponent("StringSet.java")
            try """
                package fixture;
                public abstract class StringSet implements java.util.Set<String>, java.util.SequencedSet<String> {
                }
                """.write(to: fixture, atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            let javac = try jvmTool("javac", ["-d", classes.path, "StringSet.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let artifact = root.appendingPathComponent("stringset.jar")
            let packaged = try jvmTool("jar", ["cf", artifact.path, "-C", classes.path, "."], root: root)
            try #require(packaged.exitCode == 0, "\(packaged.stderr)")

            let consumer = """
                import fixture.StringSet
                import java.util.Objects

                fun probe(v: StringSet) {
                    v.forEach { println(it.length) }
                    println(Objects.requireNonNull("x"))
                }
                """
            let (_, exitCode, diagnostics) = try m22Build(
                root: root,
                sources: [("Consumer.kt", consumer)],
                name: "consumer.jar",
                classpath: [artifact.path]
            )
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
        }
    }
}
#endif
