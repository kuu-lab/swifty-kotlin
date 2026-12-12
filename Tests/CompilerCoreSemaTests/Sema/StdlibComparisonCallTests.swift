@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StdlibComparisonCallTests {
    @Test
    func fixedArityCallsBindTheirPrimitiveOverloads() throws {
        let cases: [(type: String, name: String, arity: Int, kind: StdlibSpecialCallKind)] = [
            ("Int", "maxOf", 2, .maxOfInt), ("Int", "maxOf", 3, .maxOfInt3),
            ("Long", "maxOf", 2, .maxOfLong), ("Long", "maxOf", 3, .maxOfLong3),
            ("Double", "maxOf", 2, .maxOfDouble), ("Double", "maxOf", 3, .maxOfDouble3),
            ("Float", "maxOf", 2, .maxOfFloat), ("Float", "maxOf", 3, .maxOfFloat3),
            ("Int", "minOf", 2, .minOfInt), ("Int", "minOf", 3, .minOfInt3),
            ("Long", "minOf", 2, .minOfLong), ("Long", "minOf", 3, .minOfLong3),
            ("Double", "minOf", 2, .minOfDouble), ("Double", "minOf", 3, .minOfDouble3),
            ("Float", "minOf", 2, .minOfFloat), ("Float", "minOf", 3, .minOfFloat3),
            ("Byte", "minOf", 2, .minOfByte), ("Byte", "minOf", 3, .minOfByte3),
            ("Short", "minOf", 2, .minOfShort), ("Short", "minOf", 3, .minOfShort3),
        ]
        let source = cases.enumerated().map { index, probe in
            let names = (0 ..< probe.arity).map { "value\(index)_\($0)" }
            let parameters = names.map { "\($0): \(probe.type)" }.joined(separator: ", ")
            let arguments = names.joined(separator: ", ")
            return "fun probe\(index)(\(parameters)): \(probe.type) = \(probe.name)(\(arguments))"
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        for (index, probe) in cases.enumerated() {
            let firstArgument = ctx.interner.intern("value\(index)_0")
            let call = try #require(firstExprID(in: ast) { _, expr in
                guard case let .call(_, _, args, _) = expr, let argument = args.first,
                      case let .nameRef(name, _) = ast.arena.expr(argument.expr)
                else { return false }
                return name == firstArgument
            })
            #expect(sema.bindings.stdlibSpecialCallKind(for: call) == probe.kind)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let resultType = try #require(sema.bindings.exprType(for: call))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "comparisons", probe.name])
            #expect(signature.parameterTypes == Array(repeating: resultType, count: probe.arity))
            #expect(signature.returnType == resultType)
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(!signature.valueParameterIsVararg.contains(true))
        }
    }

    @Test
    func shadowingKeepsLocalAndTopLevelBindings() throws {
        let ctx = try semaContext(from: """
        fun minOf(a: Int, b: Int): Int = a + b
        fun probe(): Int {
            val maxOf: (Int, Int) -> Int = { a, b -> a + b }
            return maxOf(1, 2) + minOf(1, 2)
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localCall = try #require(nameRefCallExprID(named: "maxOf", in: ast, interner: ctx.interner))
        let topLevelCall = try #require(nameRefCallExprID(named: "minOf", in: ast, interner: ctx.interner))
        #expect(sema.bindings.stdlibSpecialCallKind(for: localCall) == nil)
        #expect(sema.bindings.stdlibSpecialCallKind(for: topLevelCall) == nil)

        let chosen = try #require(sema.bindings.callBinding(for: topLevelCall)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(chosen))
        #expect(symbol.fqName == [ctx.interner.intern("minOf")])
        guard case .localValue = sema.bindings.callableTarget(for: localCall) else {
            Issue.record("Expected the local maxOf value to be called")
            return
        }
    }
}
