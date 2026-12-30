@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AddAllFallbackArgumentReuseTests {
    @Test
    func declarationlessFallbackRetainsSelectedArgumentAndSingleFactoryEvaluation() throws {
        let ctx = try kirContext(from: """
            var count = 0
            fun arrayFactory(x: Array<Int>): Array<Int> { count++; return x }
            fun seqFactory(x: Sequence<Int>): Sequence<Int> { count++; return x }
            fun iterableFactory(x: Iterable<Int>): Iterable<Int> { count++; return x }
            fun array(xs: MutableList<Int>, input: Array<Int>): Boolean = xs.addAll(input)
            fun sequence(xs: MutableList<Int>, input: Sequence<Int>): Boolean = xs.addAll(input)
            fun iterable(xs: MutableList<Int>, input: Iterable<Int>): Boolean = xs.addAll(input)
            fun collection(xs: MutableList<Int>, input: Collection<Int>): Boolean = xs.addAll(input)
            fun arrayCall(xs: MutableList<Int>, input: Array<Int>): Boolean = xs.addAll(arrayFactory(input))
            fun sequenceCall(xs: MutableList<Int>, input: Sequence<Int>): Boolean = xs.addAll(seqFactory(input))
            fun iterableCall(xs: MutableList<Int>, input: Iterable<Int>): Boolean = xs.addAll(iterableFactory(input))
            fun lexical(xs: MutableList<Int>, input: String): String {
                fun MutableList<Int>.addAll(data: String): String = data
                return xs.addAll(data = input)
            }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let bulkCalls = memberCallExprIDs(named: "addAll", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(bulkCalls.count == 8)
        var booleanBulkCount = 0
        var lexicalCount = 0
        for call in bulkCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if signature.returnType == sema.types.stringType {
                lexicalCount += 1
                #expect(signature.parameterTypes == [sema.types.stringType])
            } else {
                booleanBulkCount += 1
                #expect(signature.returnType == sema.types.booleanType)
            }
        }
        #expect(booleanBulkCount == 7)
        #expect(lexicalCount == 1)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (functionName, factoryName) in [
            ("arrayCall", "arrayFactory"), ("sequenceCall", "seqFactory"), ("iterableCall", "iterableFactory"),
        ] {
            let factory = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(factoryName)]))
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == functionName })
            let count = function.body.filter {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == factory }
                return false
            }.count
            #expect(count == 1, "\(functionName)")
        }
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func declarationlessInvalidBulkArgumentsStillFailOrdinaryDiagnostics() throws {
        let ctx = try semaContext(from: """
            fun wrongArray(xs: MutableList<Int>, input: Array<String>): Boolean = xs.addAll(input)
            fun wrongSeq(xs: MutableList<Int>, input: Sequence<String>): Boolean = xs.addAll(input)
            fun wrongScalar(xs: MutableList<Int>): Boolean = xs.addAll(42)
            fun wrongArity(xs: MutableList<Int>): Boolean = xs.addAll()
            """, expecting: [.error(count: 4)], includeStdlib: false)
        let codes = ctx.errorDiagnostics.map(\.code)
        #expect(codes.filter { $0 == "KSWIFTK-SEMA-0473" }.count == 3)
        #expect(codes.filter { $0 == "KSWIFTK-SEMA-0480" }.count == 1)
    }
}
