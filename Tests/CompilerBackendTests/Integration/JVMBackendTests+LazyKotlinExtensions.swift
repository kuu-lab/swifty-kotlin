#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func lazyPackageLookupIncludesSameAndStarImportsWithoutNamesakePackages() throws {
        try withWorkspace { root in
            let providers = [
                "Same.kt": """
                package dep.same
                class LocalBox(val value: Int)
                typealias AliasBox = LocalBox
                fun sameLabel(): String = "same"
                """,
                "Other.kt": """
                package dep.other
                class StarBox(val value: Int)
                fun starLabel(): String = "star"
                """,
                "Unused.kt": """
                package dep.unused
                class LocalBox(val value: Int)
                class StarBox(val value: Int)
                fun sameLabel(): String = "wrong"
                fun starLabel(): String = "wrong"
                """,
            ]
            for (file, source) in providers {
                try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            }
            let provider = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", providers.keys.sorted() + ["-d", provider.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumerPath = root.appendingPathComponent("consumer.kt").path
            var previous: [String: String]?
            for samePackageStar in [false, true] {
                let source = """
                package dep.same
                \(samePackageStar ? "import dep.same.*" : "")
                import dep.other.*
                fun main() {
                    println(AliasBox(7).value)
                    println(StarBox(9).value)
                    println(sameLabel())
                    println(starLabel())
                }
                """
                let index = try JVMClasspathIndex.load([provider.path], automaticLazyClasspathMemberLimit: 1)
                #expect(index.lazyClassNames.contains("dep/unused/UnusedKt"))
                let ctx = CompilationContext(
                    options: CompilerOptions(
                        moduleName: "LazyPackageTest", inputs: [consumerPath],
                        outputPath: root.appendingPathComponent("out").path,
                        emit: .jvmJar, target: .hostDefault(), includeStdlib: false,
                        allowDefaultStdlibLibrary: false
                    ),
                    sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
                )
                _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
                try index.inject(into: ctx)
                let prefix = "<kswiftk-jvm-import>/"
                let declarations = Dictionary(uniqueKeysWithValues: ctx.sourceManager.fileIDs().compactMap { id -> (String, String)? in
                    let path = ctx.sourceManager.path(of: id)
                    guard path.hasPrefix(prefix) else { return nil }
                    return (String(path.dropFirst(prefix.count)), String(decoding: ctx.sourceManager.contents(of: id), as: UTF8.self))
                })
                #expect(Set(declarations.keys) == ["dep/same/SameKt.kt", "dep/same/LocalBox.kt", "dep/other/OtherKt.kt", "dep/other/StarBox.kt"])
                #expect(declarations["dep/same/SameKt.kt"]?.contains("typealias `AliasBox`") == true)
                #expect(declarations["dep/other/OtherKt.kt"]?.contains("external fun `starLabel`") == true)
                if let previous { #expect(previous == declarations) }
                previous = declarations
            }
        }
    }

    @Test
    func lazyKotlinFileFacadeCallablesResolveBySourceName() throws {
        try withWorkspace { root in
            try """
            package dep.links
            fun String?.asLink(): String = this ?: "missing"
            fun Int.asLink(): String = "id=$this"
            fun ordinary(value: String): String = value
            """.write(to: root.appendingPathComponent("Links.kt"), atomically: true, encoding: .utf8)
            let library = try jvmTool("kotlinc", ["Links.kt", "-d", "links.jar"], root: root)
            try #require(library.exitCode == 0, "\(library.stderr)")

            // Push the user classpath over the automatic lazy-injection threshold
            // without making AndroidX-sized fixtures part of the test.
            let fields = (0..<20_000).map { "public static int f\($0);" }.joined(separator: "\n")
            try "package dep;\npublic class Big {\n\(fields)\n}\n".write(
                to: root.appendingPathComponent("Big.java"), atomically: true, encoding: .utf8
            )
            let bigClasses = try jvmTool("javac", ["--release", "8", "-d", "big-classes", "Big.java"], root: root)
            try #require(bigClasses.exitCode == 0, "\(bigClasses.stderr)")
            let bigJar = try jvmTool("jar", ["cf", "big.jar", "-C", "big-classes", "."], root: root)
            try #require(bigJar.exitCode == 0, "\(bigJar.stderr)")

            let classpath = [
                root.appendingPathComponent("links.jar").path,
                root.appendingPathComponent("big.jar").path,
            ]
            let runtime = try m11Runtime()
            let cases: [(file: String, name: String, imports: String, call: String)] = [
                ("Main.kt", "named", "import dep.links.asLink\nimport dep.links.ordinary", "asLink"),
                ("Main.kt", "star", "import dep.links.*", "asLink"),
                ("Main.kt", "alias", "import dep.links.asLink as link\nimport dep.links.ordinary", "link"),
                ("Main.kt", "facade", "import dep.links.LinksKt\nimport dep.links.asLink\nimport dep.links.ordinary", "asLink"),
            ]
            for (file, name, imports, call) in cases {
                let source = """
                \(imports)
                fun main() {
                    val missing: String? = null
                    println("host".\(call)())
                    println(missing.\(call)())
                    println(7.\(call)())
                    println(ordinary("ok"))
                }
                """
                let app = try m22Build(root: root, sources: [(file, source)], name: "app-\(name).jar", classpath: classpath)
                try #require(app.1 == 0, "\(name): \(app.2.map(\.message))")
                let run = try java(["-cp", ([app.0.path] + classpath + [runtime]).joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(name): \(run.stderr)")
                #expect(run.stdout == "host\nmissing\nid=7\nok\n", "\(name)")
                #expect(run.stderr.isEmpty, "\(name)")
            }
        }
    }
}
#endif
