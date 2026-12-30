@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ArchivedCollectionExtensionDispatchTests {
    @Test
    func importedOverrideUsesItsProducerLinkage() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("OverrideLibrary.kklib")

        try withTemporaryFile(contents: """
        package producer
        fun Collection<Int?>.requireNoNulls(): String = "imported"
        """) { path in
            let producer = makeCompilationContext(
                inputs: [path], moduleName: "OverrideLibrary", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToLowering(producer)
            try CodegenPhase().run(producer)
        }
        try withTemporaryFile(contents: """
        package consumer
        import producer.requireNoNulls
        private fun Collection<Int?>.requireNoNulls(): String = "package"
        fun use(values: Collection<Int?>): String = values.requireNoNulls()
        """) { path in
            let consumer = makeCompilationContext(
                inputs: [path], searchPaths: [library.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(consumer)
            let sema = try #require(consumer.sema)
            let interner = consumer.interner
            let fqn = ["producer", "requireNoNulls"].map(interner.intern)
            let imported = try #require(sema.symbols.lookupAll(fqName: fqn).first {
                sema.symbols.symbol($0)?.flags.contains(.importedLibrary) == true
            })
            let linkage = try #require(sema.symbols.externalLinkName(for: imported))
            let module = try #require(consumer.kir)
            let function = try #require(findAllKIRFunctions(in: module).first {
                $0.name == interner.intern("use")
            })
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == imported && interner.resolve(callee) == linkage && arguments.count == 1
            })
        }
    }
}


@Suite
struct CompatibilityBuilderArgumentMappingTests {
    @Test(arguments: [false, true])
    func mappedReceiverLambdaKeepsArgumentsAndDiagnostics(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("BuilderMapping.kklib")
        let providerPath = "/virtual/mapping-provider.kt"
        let consumerPath = "/virtual/mapping-consumer.kt"
        let declarations = """
            package provider
            fun <T> gather(block:MutableList<T>.()->Unit):T = null as T
            fun gather(block:()->Unit):String = "ordinary"
            fun <T> named(seed:Int=0, builder:MutableList<T>.()->Unit):T = null as T
            fun named(seed:Int=0, ordinary:()->Unit):String = "ordinary"
            fun <T> varargBuilder(vararg seed:Int, block:MutableList<T>.()->Unit):T = null as T
            fun varargBuilder(vararg seed:Int, block:()->Unit):String = "ordinary"
            fun <T> two(first:MutableList<T>.()->Unit, second:MutableList<T>.()->Unit):T = null as T
            fun two(first:()->Unit, second:()->Unit):String = "ordinary"
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "BuilderMapping", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        func context(_ source: String) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [consumerPath] : [providerPath, consumerPath],
                searchPaths: imported ? [library.path] : [], includeStdlib: false,
                allowDefaultStdlibLibrary: false)
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            }
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
            return ctx
        }
        let good = context("""
            package client
            import provider.*
            fun direct():String = gather<String> { add("x") }
            fun namedExplicit():String = named<String>(builder={ add("x") })
            fun namedDefault():String = named<String> { add("x") }
            fun varargExplicit():String = varargBuilder<String>(1,2) { add("x") }
            fun typed():String { val callback:()->Unit = {}; return gather(callback) }
            fun explicitMulti():String = two<String>({ add("x") }, { add("y") })
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        var callsByName: [String: [CallBinding]] = [:]
        for (expr, binding) in sema.bindings.callBindings {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.first == good.interner.intern("provider"),
                  ["gather", "named", "varargBuilder", "two"].contains(good.interner.resolve(symbol.name))
            else { continue }
            #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
            callsByName[good.interner.resolve(symbol.name), default: []].append(binding)
        }
        let gathers = try #require(callsByName["gather"])
        #expect(gathers.count == 2)
        #expect(gathers.allSatisfy { $0.parameterMapping == [0: 0] })
        #expect(gathers.filter { $0.substitutedTypeArguments == [sema.types.stringType] }.count == 1)
        #expect(gathers.filter { $0.substitutedTypeArguments.isEmpty }.count == 1)
        for (name, mapping, count) in [
            ("named", [0: 1], 2),
            ("varargBuilder", [0: 0, 1: 0, 2: 1], 1),
            ("two", [0: 0, 1: 1], 1),
        ] {
            let calls = try #require(callsByName[name])
            #expect(calls.count == count)
            #expect(calls.allSatisfy { $0.parameterMapping == mapping && $0.substitutedTypeArguments == [sema.types.stringType] })
        }
        let bad = context("""
            package client
            import provider.*
            fun badTypeArgs() = gather<String,Int> { add("x") }
            fun badLabel() = named<String>(missing={ add("x") })
            fun badArity() = gather<String>({}, {})
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
            == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0023"])
    }
}
