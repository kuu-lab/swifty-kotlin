@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceMinusDeclaredArgumentsTests {
    @Test
    func bulkMinusUsesOfficialParameterNamesAndOrdinaryReceiverScopes() throws {
        let ctx = try semaContext(from: """
        fun explicit(values: Sequence<Int>, array: Array<Int>, iterable: Iterable<Int>, sequence: Sequence<Int>) = listOf(
            values.minus(elements = array), values.minus(elements = iterable), values.minus(elements = sequence)
        )
        fun Sequence<Int>.implicit(array: Array<Int>, iterable: Iterable<Int>, sequence: Sequence<Int>) = listOf(
            minus(elements = array), minus(elements = iterable), minus(elements = sequence), minus(element = 1)
        )
        fun local(): String {
            fun Sequence<Int>.minus(label: String): String = label
            return sequenceOf(1).minus(label = "local")
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let minusName = ctx.interner.intern("minus")
        var bulkCalls = 0
        var scalarCalls = 0
        var localCalls = 0
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.origin(of: range.start.file) == .user,
                  let symbol = sema.symbols.symbol(binding.chosenCallee), symbol.name == minusName else { continue }
            let callee = binding.chosenCallee
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let parameter = try #require(signature.valueParameterSymbols.first)
            let paramName = try #require(sema.symbols.symbol(parameter)?.name)
            let candidateFile = sema.symbols.sourceFileID(for: callee) ?? symbol.declSite?.start.file
            let file = try #require(candidateFile)
            if ctx.sourceManager.origin(of: file) == .user {
                localCalls += 1
                #expect(ctx.interner.resolve(paramName) == "label")
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            } else {
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "minus"])
                if ctx.interner.resolve(paramName) == "elements" {
                    bulkCalls += 1
                } else {
                    #expect(ctx.interner.resolve(paramName) == "element")
                    scalarCalls += 1
                }
            }
        }
        #expect(bulkCalls == 6)
        #expect(scalarCalls == 1)
        #expect(localCalls == 1)
    }

    @Test
    func rejectsOldAndUnknownNamedArguments() throws {
        let ctx = try semaContext(from: """
        fun badArray() = sequenceOf(1).minus(other = arrayOf(1))
        fun badIterable() = sequenceOf(1).minus(other = listOf(1))
        fun badSequence() = sequenceOf(1).minus(other = sequenceOf(1))
        fun badLabel() = sequenceOf(1).minus(wrong = 1)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 4)
    }
}
