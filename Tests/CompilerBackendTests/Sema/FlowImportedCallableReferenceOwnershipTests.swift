@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FlowImportedCallableReferenceOwnershipTests {
    @Test(arguments: [true, false])
    func memberReferencesKeepTheirDeclaredOwnerBinder(isFlow: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let providerPath = "/virtual/reference-owner-provider.kt"
        let clientPath = "/virtual/reference-owner-client.kt"
        let library = directory.appendingPathComponent("ReferenceOwner.kklib")
        let pkg = isFlow ? "kotlinx.coroutines.flow" : "example"
        let ownerName = isFlow ? "Flow" : "Box"
        let argumentName = isFlow ? "FlowCollector" : "Sink"
        let memberName = isFlow ? "collect" : "consume"
        let provider = """
        package \(pkg)
        interface \(ownerName)<out T> { suspend fun \(memberName)(collector: \(argumentName)<T>) }
        fun interface \(argumentName)<in T> { suspend fun emit(value: T) }
        suspend fun <T> \(ownerName)<T>.\(memberName)(collector: suspend (T) -> Unit) {}
        """
        let consumer = """
        import \(pkg).*
        fun <T> extensionRef(source: \(ownerName)<T>): suspend (suspend (T) -> Unit) -> Unit = source::\(memberName)
        fun <T> memberRef(source: \(ownerName)<T>): suspend (\(argumentName)<T>) -> Unit = source::\(memberName)
        fun fixed(source: \(ownerName)<Int>): suspend (\(argumentName)<Int>) -> Unit = source::\(memberName)
        suspend fun <T> direct(source: \(ownerName)<T>, collector: \(argumentName)<T>) { source.\(memberName)(collector) }
        """
        let producer = CompilerTestSupport.makeCompilationContext(
            inputs: [providerPath], moduleName: "ReferenceOwner", emit: .library,
            outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        try CompilerTestSupport.runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        try #require(!producer.diagnostics.hasError)
        for imported in [false, true] {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [clientPath] : [providerPath, clientPath],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: clientPath, contents: Data(consumer.utf8))
            try CompilerTestSupport.runSema(ctx)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let packagePath = pkg.split(separator: ".").map { ctx.interner.intern(String($0)) }
            let ownerPath = packagePath + [ctx.interner.intern(ownerName)]
            let argumentPath = packagePath + [ctx.interner.intern(argumentName)]
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerPath))
            let argument = try #require(sema.symbols.lookupNominal(fqName: argumentPath))
            let parameters = sema.types.nominalTypeParameterSymbols(for: owner)
            try #require(parameters.count == 1)
            #expect(sema.types.nominalTypeParameterVariances(for: owner) == [.out])
            #expect(sema.types.nominalTypeParameterVariances(for: argument) == [.in])
            let member = try #require(sema.symbols.lookup(fqName: ownerPath + [ctx.interner.intern(memberName)]))
            let extensionFunction = try #require(sema.symbols.lookup(fqName: packagePath + [ctx.interner.intern(memberName)]))
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == parameters)
            let argumentType = try #require(signature.parameterTypes.first)
            guard case let .classType(collector) = sema.types.kind(of: argumentType),
                  case let .invariant(element)? = collector.args.first,
                  case let .typeParam(parameter) = sema.types.kind(of: element)
            else { Issue.record("Expected the declared collector parameter"); continue }
            #expect(collector.classSymbol == argument)
            #expect(parameter.symbol == parameters[0])
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            var selected: [SymbolID] = []
            var direct: [SymbolID] = []
            for i in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(i))
                guard let expression = ast.arena.expr(id),
                      let range = ast.arena.exprRange(id),
                      ctx.sourceManager.path(of: range.start.file) == clientPath
                else { continue }
                switch expression {
                case .callableRef:
                    selected.append(try #require(sema.bindings.callableReferenceBinding(for: id)?.chosenCallee))
                case let .memberCall(_, name, _, _, _) where ctx.interner.resolve(name) == memberName:
                    direct.append(try #require(sema.bindings.callBinding(for: id)?.chosenCallee))
                default: break
                }
            }
            #expect(selected == [extensionFunction, member, member])
            #expect(direct == [member])
        }
    }
}
