#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaClasspathStaticMethodsAreAvailableInStarImports() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Tools {
                public static <T> T same(T value) { return value; }
            }
            """.write(to: root.appendingPathComponent("Tools.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Tools.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Tools.*
                            fun main() {
                                val copied: String = same("ok")
                                println(copied)
                            }
                            """,
                root: root,
                expected: "ok\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaGenericOverloadsContextualizeEmptyCollectionFactories() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Tools {
                public static <T> T copy(T value) { return value; }
                public static <T> T copy(Class<T> token) { return null; }
            }
            """.write(to: root.appendingPathComponent("Tools.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let result = try jvmTool("javac", ["--release", "8", "-d", classes, "Tools.java"], root: root)
            try #require(result.exitCode == 0, "\(result.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Tools.*
                            fun main() {
                                val map: Map<Int, String> = copy(mutableMapOf())
                                val list: List<String> = copy(listOf())
                                val type: String? = copy(String::class.java)
                                println(map.size)
                                println(list.size)
                                println(type)
                            }
                            """,
                root: root,
                expected: "0\n0\nnull\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [own.path, classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func javaGenericClassLiteralKeepsCanonicalStringArguments(namesake: Bool) throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Tools {
                public static <T> T copy(T value) { return value; }
                public static <T> T copy(Class<T> token) { return null; }
            }
            """.write(to: root.appendingPathComponent("Tools.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Tools.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = namesake ? """
                import fixture.Tools
                class String
                fun main() {
                    val value: String? = Tools.copy(String::class.java)
                    println(value)
                }
                """ : """
                import fixture.Tools
                import kotlin.String as Text
                class Ordinary
                fun main() {
                    val direct: String? = Tools.copy(String::class.java)
                    val alias: Text? = Tools.copy(Text::class.java)
                    val qualified: kotlin.String? = Tools.copy(kotlin.String::class.java)
                    val primitive: Int? = Tools.copy(Int::class.java)
                    val ordinary: Ordinary? = Tools.copy(Ordinary::class.java)
                    println(direct); println(alias); println(qualified); println(primitive); println(ordinary)
                    println(String::class.java.name)
                }
                """
            let classpath = [classes] + (try m11Runtime()).components(separatedBy: ":")
            let input = root.appendingPathComponent("Main.kt")
            try source.write(to: input, atomically: true, encoding: .utf8)
            let frontend = CompilerDriver().runFrontend(options: CompilerOptions(
                moduleName: "ClassLiteral", inputs: [input.path],
                outputPath: root.appendingPathComponent("unused.jar").path,
                emit: .jvmJar, target: .hostDefault(), jvmClasspath: classpath
            ))
            try #require(!frontend.diagnostics.contains { $0.severity == .error }, "\(frontend.diagnostics.map(\.message))")
            let ctx = frontend.context
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            var canonicalCount = 0
            for (id, target) in sema.bindings.classRefTargetTypes {
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
                guard case let .classType(literal) = sema.types.kind(of: target),
                      let declaration = sema.symbols.symbol(literal.classSymbol),
                      let result = sema.bindings.exprType(for: id),
                      case let .kClassType(kClass) = sema.types.kind(of: result) else {
                    Issue.record("Expected a selected nominal unbound class literal")
                    continue
                }
                let fqName = declaration.fqName.map(ctx.interner.resolve)
                if fqName == ["kotlin", "String"] {
                    canonicalCount += 1
                    #expect(kClass.argument == sema.types.stringType)
                } else if fqName == ["kotlin", "Int"] {
                    #expect(kClass.argument == sema.types.intType)
                } else {
                    #expect(fqName == (namesake ? ["String"] : ["Ordinary"]))
                    #expect(kClass.argument == target)
                }
            }
            #expect(canonicalCount == (namesake ? 0 : 4))
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)],
                                   classpath: classpath,
                                   expected: namesake ? "null\n" : "null\nnull\nnull\nnull\nnull\njava.lang.String\n",
                                   expectEmptyStderr: true)
        }
    }
}
#endif
