@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionReductionPrivateVisibilityTests {
    @Test
    func implicitReductionUsesOrdinaryFileVisibility() throws {
        let context = try semaContext(from: ["""
        package kotlin.collections
        private fun <T> MutableCollection<T>.reduceOrNull(operation: (T,T)->T): T? = "private-unindexed" as T
        fun localUnindexed(x: MutableList<String>): String? = x.reduceOrNull { a,b -> a }
        """, """
        fun outsideUnindexed(x: MutableList<String>): String? = x.reduceOrNull { a,b -> a }
        """], includeStdlib: true)
        try checkPrivateReductionScope(context)
    }

    private func checkPrivateReductionScope(_ context: CompilationContext) throws {
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var rows = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user,
                  case let .memberCall(_, name, _, _, _) = expr,
                  context.interner.resolve(name) == "reduceOrNull" else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(classType) = sema.types.kind(of: receiver) else {
                Issue.record("Expected declared reduction receiver")
                continue
            }
            let owner = sema.symbols.symbol(classType.classSymbol)?.fqName.map(context.interner.resolve)
            if rows == 0 {
                #expect(owner == ["kotlin", "collections", "MutableCollection"])
                #expect(symbol.visibility == .private)
                #expect(symbol.declSite?.start.file == range.start.file)
                #expect(signature.typeParameterSymbols.count == 1)
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
            } else {
                #expect(owner == ["kotlin", "collections", "Iterable"])
                #expect(symbol.visibility == .public)
                #expect(signature.typeParameterSymbols.count == 2)
                #expect(binding.substitutedTypeArguments == [sema.types.stringType, sema.types.stringType])
                let bundled = symbol.declSite.map {
                    context.sourceManager.origin(of: $0.start.file) == .bundledStdlib
                } == true
                #expect(bundled || sema.symbols.isImportedStdlibSymbol(binding.chosenCallee))
            }
            #expect(binding.parameterMapping == [0: 0])
            rows += 1
        }
        #expect(rows == 2)
    }
}
