@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IncrementDecrementInferenceTests {
    @Test
    func builtinIncrementUsesReceiverTypeAndStatementContinues() throws {
        let ctx = try semaContext(from: """
        fun update(start: Int): Int {
            var counter = start
            counter--
            counter += 1
            return ++counter
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let updates = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { id, _ in
            ast.arena.isIncrementDecrement(id)
        }
        #expect(updates.count == 2)
        for id in updates {
            let expected = ast.arena.incrementDecrementReturnsValue(id) ? sema.types.intType : sema.types.unitType
            #expect(sema.bindings.exprType(for: id) == expected)
        }
    }

    @Test
    func customOperatorUsesResultTypeInPrefixAndUnitInStatement() throws {
        let ctx = try semaContext(from: """
        interface Counter
        class Updated : Counter
        operator fun Counter.inc(): Updated = Updated()
        operator fun Counter.dec(): Updated = Updated()

        fun update(start: Counter): Counter {
            var counter = start
            counter--
            return ++counter
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let updates = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { id, _ in
            ast.arena.isIncrementDecrement(id)
        }
        #expect(updates.count == 2)
        for id in updates {
            let operatorCall = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: operatorCall.chosenCallee))
            let expected = ast.arena.incrementDecrementReturnsValue(id) ? signature.returnType : sema.types.unitType
            #expect(sema.bindings.exprType(for: id) == expected)
        }
    }

    @Test
    func immutableBuiltinAndValidCustomOperatorReportReassignment() throws {
        _ = try semaContext(from: """
        class Counter
        operator fun Counter.inc(): Counter = Counter()

        fun builtin(input: Int) {
            input++
        }

        fun custom(input: Counter) {
            ++input
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0014", containing: "Val cannot be reassigned.", count: 2),
        ], includeStdlib: false)
    }

    @Test
    func operatorDiagnosticsPrecedeImmutableReassignment() throws {
        _ = try semaContext(from: """
        class Missing
        class Incompatible
        operator fun Incompatible.dec(): Int = 0

        fun missing(input: Missing) {
            ++input
        }

        fun incompatible(input: Incompatible) {
            input--
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload found for operator 'inc'."),
            .error("KSWIFTK-SEMA-0303", containing: "Operator 'dec' result type must be assignable"),
        ], includeStdlib: false)
    }
}
