#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func catalogExtensionsRequireUniqueMatchingFacadeMetadata() throws {
        try withWorkspace { root in
            let provider = """
                @file:JvmName("Factories")
                package kotlin.reflect.full
                import kotlin.reflect.KClass

                @JvmName("factory")
                fun <V : Any> KClass<V>.createInstance(): V = error("factory")
                @JvmName("wrongReceiver")
                fun <V : Any> KClass<String>.createInstance(): V = error("wrong receiver")
                @JvmName("notExtension")
                fun <V : Any> createInstance(type: KClass<V>): V = error("not an extension")
                """
            let consumer = """
                import kotlin.reflect.KClass
                import kotlin.reflect.full.createInstance as make
                class Local { fun createInstance(): String = "local" }
                fun <T : Any> selected(type: KClass<T>): T = type.make()
                fun control(local: Local): String = local.createInstance()
                """
            let input = root.appendingPathComponent("Local.kt")
            let jar = root.appendingPathComponent("factories.jar")
            try consumer.write(to: input, atomically: true, encoding: .utf8)
            try provider.write(to: root.appendingPathComponent("Factories.kt"), atomically: true, encoding: .utf8)
            let build = try jvmTool("kotlinc", [
                "-no-reflect", "-Xallow-kotlin-package", "Factories.kt", "-d", jar.path,
            ], root: root)
            try #require(build.exitCode == 0, "\(build.stderr)")
            let reflect = try #require(try m11Runtime().components(separatedBy: ":").last)
            let extract = try jvmTool("jar", ["xf", reflect, "kotlin/reflect/full/KClasses.class"], root: root)
            try #require(extract.exitCode == 0, "\(extract.stderr)")
            for (classpath, expected) in [([jar.path], true), ([jar.path, root.path], false), ([], false)] {
                let ctx = makeBackendTestContext(options: CompilerOptions(
                    moduleName: "Local", inputs: [input.path], outputPath: root.appendingPathComponent("classes").path,
                    emit: .jvmClass, target: .hostDefault(), jvmClasspath: classpath
                ))
                for phase: CompilerPhase in [
                    LoadSourcesPhase(), JVMPreparationPhase(), LexPhase(), ParsePhase(), BuildASTPhase(), SemaPhase(),
                ] {
                    try phase.run(ctx)
                }
                let errors = ctx.errorDiagnostics
                try #require(errors.isEmpty, "\(errors.map(\.message))")
                let ast = try #require(ctx.ast)
                let sema = try #require(ctx.sema)
                let imports = try #require(ctx.jvmImports)
                var calls: [String] = []
                for index in ast.arena.exprs.indices {
                    let id = ExprID(rawValue: Int32(index))
                    guard let range = ast.arena.exprRange(id), ctx.sourceManager.origin(of: range.start.file) == .user,
                          case let .memberCall(_, name, _, _, _) = ast.arena.expr(id) else { continue }
                    let call = ctx.interner.resolve(name)
                    calls.append(call)
                    let binding = try #require(sema.bindings.callBinding(for: id))
                    let symbol = binding.chosenCallee
                    let declaration = try #require(sema.symbols.symbol(symbol))
                    let site = try #require(declaration.declSite)
                    let fromCatalog = ctx.jvmStdlibDeclarationFiles.contains(site.start.file)
                    #expect(fromCatalog == (call == "make"))
                    if fromCatalog {
                        #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "reflect", "full", "createInstance"])
                        #expect(sema.symbols.functionSignature(for: symbol)?.receiverType != nil)
                    }
                    let method = imports.method(for: symbol)
                    #expect(imports.isExtension(symbol) == (expected && fromCatalog))
                    if expected && fromCatalog {
                        let target = try #require(method)
                        #expect(target.owner == "kotlin/reflect/full/Factories")
                        #expect(target.name == "factory")
                        #expect(target.descriptor == "(Lkotlin/reflect/KClass;)Ljava/lang/Object;")
                        #expect(target.isStatic)
                    } else {
                        #expect(method == nil)
                    }
                }
                #expect(calls.sorted() == ["createInstance", "make"])
            }
        }
    }
}
#endif
