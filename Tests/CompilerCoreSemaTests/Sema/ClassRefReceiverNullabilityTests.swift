@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ClassRefReceiverNullabilityTests {
    @Test
    func typedBoundaryPreservesResultsAndRejectsInvalidWire() {
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 0, 0]) == false)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 1, 0]) == true)
        #expect(LeanParser.classRefReceiverCanBeNull([1, 1, 1, 0, 1, 0]) == false)
        #expect(LeanParser.classRefReceiverCanBeNull([]) == nil)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 0]) == nil)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 1, 0, 1, 1]) == nil)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 0, 0, 0]) == nil)
    }

    @Test
    func nonNullableBoundsIntersectionsAndStableFlowBindValueReceivers() throws {
        let ctx = try semaContext(from: """
        interface First
        interface Second
        fun <T : Any> bounded(value: T) = value::class
        fun <U : Any, T : U> transitive(value: T) = value::class
        fun <T> multiple(value: T) where T : First, T : Second = value::class
        fun <T> intersection(value: T & Any) = value::class
        fun <T> guarded(value: T) = if (value != null) value::class else null
        fun asserted(value: String?) = value!!::class
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.boundClassRefExprs.count == 6)
        for ref in sema.bindings.boundClassRefExprs {
            let target = try #require(sema.bindings.classRefTargetType(for: ref))
            let result = try #require(sema.bindings.exprType(for: ref))
            guard case let .classType(kClass) = sema.types.kind(of: result) else {
                Issue.record("Expected a KClass result")
                continue
            }
            #expect(kClass.classSymbol == sema.types.kClassInterfaceSymbol)
            #expect(kClass.args == [.out(target)])
        }
    }

    @Test(arguments: [
        "fun test(value: Any?) = value::class",
        "fun <T> test(value: T) = value::class",
        "fun <T : Any> test(value: T?) = value::class",
        "fun <U : Any?, T : U> test(value: T) = value::class",
        "fun <T> test(value: T) = if (value == null) value::class else null",
    ])
    func nullableValueReceiversReportDiagnostic(source: String) throws {
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-CLASS-REF-NULLABLE", containing: "class literal has a nullable type")],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.boundClassRefExprs.isEmpty)
    }

    @Test
    func cyclicUpperBoundsTerminateAndLeaveTheReceiverNullable() throws {
        let ctx = try semaContext(
            from: "fun <T : U, U : T> cyclic(value: T) = value::class",
            expecting: [.error("KSWIFTK-SEMA-CLASS-REF-NULLABLE")],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let function = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("cyclic")]))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        try #require(signature.typeParameterSymbols.count == 2)
        let parameters = signature.typeParameterSymbols
        for (parameter, successor) in zip(parameters, parameters.reversed()) {
            let bound = try #require(sema.symbols.typeParameterUpperBounds(for: parameter).first)
            guard case let .typeParam(target) = sema.types.kind(of: bound) else {
                Issue.record("Expected a type parameter as the cyclic bound")
                continue
            }
            #expect(target.symbol == successor)
        }
    }
}
