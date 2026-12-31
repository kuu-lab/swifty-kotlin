import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ScopeSamPropertyReferenceTests {
    @Test(arguments: [false, true], [
        "bound", "unbound", "closed", "sibling", "near", "open", "nominal", "function",
        "structural", "explicit", "wrong", "arity",
    ])
    func ordinarySamArgumentsUseTheSelectedSignature(imported: Bool, mode: String) throws {
        let supplier = "fun interface Supplier { fun get(): Int }\n"
        let ordinary = supplier + "fun accept(s: Supplier): Int = s.get()\n"
        let source = switch mode {
        case "unbound": "fun interface Supplier { fun get(v: V): Int }\nfun accept(s: Supplier): Int = s.get(V(9))\nfun ref() = accept(V::item)"
        case "closed": "fun interface Supplier<T> { fun get(): T }\nfun accept(s: Supplier<Int>): Int = s.get()\nfun ref(v: V) = accept(v::item)"
        case "sibling": supplier + """
            fun interface Other { fun get(): String }
            fun accept(n: Int, s: Supplier): Int = n + s.get()
            fun accept(n: String, s: Other): String = s.get()
            fun ref(v: V) = accept(8, v::item)
            """
        case "near": "fun interface Supplier { fun get(): String }\nfun accept(s: Supplier): String = s.get()\nfun ref(v: V) = accept(v::item)"
        case "open": "fun interface Supplier<T> { fun get(): T }\nfun <T> accept(s: Supplier<T>): T = s.get()\nfun ref(v: V) = accept(v::item)"
        case "nominal": ordinary + "fun ref(v: V) = accept(v::n)"
        case "function": ordinary + "fun number(): Int = 7\nfun ref() = accept(::number)"
        case "structural": ordinary + "fun accept(f: () -> String): String = f()\nfun ref(v: V) = accept(v::item)"
        case "explicit": supplier + "fun ref(v: V) = Supplier(v::item)"
        case "wrong": "fun interface Supplier { fun get(): Boolean }\nfun accept(s: Supplier): Boolean = s.get()\nfun ref(v: V) = accept(v::item)"
        case "arity": ordinary + "fun ref() = accept(V::item)"
        default: ordinary + "fun ref(v: V) = accept(v::item)"
        }
        let ctx = try propertyReferenceContext(imported: imported, source: source)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }
        let reference = try #require(ids.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        if mode == "wrong" || mode == "arity" {
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
            #expect(!sema.bindings.isSamConversion(reference))
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let target = switch mode {
        case "near", "open", "structural": "app.item"
        case "function": "app.number"
        case "nominal": "lib.V.n"
        default: "lib.item"
        }
        #expect(sema.bindings.identifierSymbol(for: reference) == ctx.symbol(target))
        if mode != "explicit" {
            let call = try #require(ids.first {
                guard case let .call(_, _, args, _) = ast.arena.expr($0) else { return false }
                return args.contains { $0.expr == reference }
            })
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(ctx.interner.resolve(chosen.name) == "accept")
            if mode == "sibling" {
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes.first == sema.types.intType)
            }
        }
        if mode == "structural" {
            #expect(!sema.bindings.isSamConversion(reference))
            return
        }
        #expect(sema.bindings.isSamConversion(reference))
        let interface = try #require(sema.bindings.samInterfaceType(for: reference))
        let underlying = try #require(sema.bindings.samUnderlyingFunctionType(for: reference))
        guard case let .classType(nominal) = sema.types.kind(of: interface),
              case let .functionType(function) = sema.types.kind(of: underlying) else {
            Issue.record("Expected the chosen SAM and its callable type")
            return
        }
        #expect(nominal.classSymbol == ctx.symbol("app.Supplier"))
        #expect(function.params.count == (mode == "unbound" ? 1 : 0))
        if mode == "open" { return }
        let result = sema.types.displayName(of: function.returnType, symbols: sema.symbols, interner: ctx.interner)
        #expect(result == (mode == "near" ? "String" : "Int"))
    }

    func propertyReferenceContext(imported: Bool, source: String, nearProperty: Bool = true) throws -> CompilationContext {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ScopeSam.kklib")
        func addLibrary(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: "__bundled_lib/Lib.kt", contents: Data("""
                package lib
                class V(val n: Int)
                val V.item: Int get() = n
                """.utf8), origin: .bundledStdlib)
        }
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [], moduleName: "ScopeSam",
                emit: .library, outputPath: artifact.path, includeStdlib: false,
                stdlibOnly: true, allowDefaultStdlibLibrary: false)
            addLibrary(producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        let path = "/virtual/ScopeSam.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { addLibrary(ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            package app
            import lib.*
            \(nearProperty ? #"val V.item: String get() = "near""# : "")
            \(source)
            """.utf8))
        try runSema(ctx)
        return ctx
    }
}
