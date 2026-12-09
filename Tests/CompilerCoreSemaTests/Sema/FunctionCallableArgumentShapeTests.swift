#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FunctionCallableArgumentShapeTests {
    @Test
    func competingExtensionsAndFunctionProperties() throws {
        let ctx = try semaContext(from: """
        class Choice {
            val pick: (Int) -> Int = { 1 }
            val collect: (IntArray) -> Int = { 2 }
            val narrow: (Byte) -> Int = { 3 }
            val nullable: ((Int) -> Int)? = null
            val callback: ((Int) -> Unit) -> Int = { 4 }
        }
        fun Choice.pick(named: Int): String = "named"
        fun Choice.collect(vararg values: Int): String = "spread"
        fun Choice.narrow(value: Int): String = "wide"
        fun Choice.nullable(value: Int): String = "nullable"
        fun Choice.callback(block: (Int, Int) -> Unit): String = "binary"
        class GenericChoice<T>(val select: (T) -> Int)
        fun <T> GenericChoice<T>.select(value: String): String = "fallback"

        fun positional(choice: Choice) = choice.pick(1)
        fun named(choice: Choice) = choice.pick(named = 1)
        fun array(choice: Choice, values: IntArray) = choice.collect(values)
        fun spread(choice: Choice, values: IntArray) = choice.collect(*values)
        fun inRange(choice: Choice) = choice.narrow(127)
        fun outOfRange(choice: Choice) = choice.narrow(128)
        fun nullableValue(choice: Choice) = choice.nullable(1)
        fun unary(choice: Choice) = choice.callback { _: Int -> }
        fun binary(choice: Choice) = choice.callback { _: Int, _: Int -> }
        fun <T> generic(choice: GenericChoice<T>, value: T) = choice.select(value)
        fun genericFallback(choice: GenericChoice<Int>) = choice.select("string")
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (owner, name, expectsProperty) in [
            ("Choice", "pick", true), ("Choice", "collect", true), ("Choice", "narrow", true),
            ("Choice", "nullable", false), ("Choice", "callback", true), ("GenericChoice", "select", true),
        ] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
            let property = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(owner), ctx.interner.intern(name)]))
            let extensionFunctions = sema.symbols.lookupAll(fqName: [ctx.interner.intern(name)])
            let function = try #require(extensionFunctions.first { sema.symbols.symbol($0)?.kind == .function })
            let propertyCalls = calls.filter { sema.bindings.callableValueCallBinding(for: $0)?.target == .localValue(property) }
            let functionCalls = calls.filter { sema.bindings.callBinding(for: $0)?.chosenCallee == function }
            #expect(propertyCalls.count == (expectsProperty ? 1 : 0), "\(name)")
            #expect(functionCalls.count == 1, "\(name)")
            if expectsProperty, let first = calls.first, let selected = propertyCalls.first {
                #expect(selected == first, "\(name)")
            }
        }
    }

    @Test
    func receiverFunctionValueCompetesWithOverloads() throws {
        let ctx = try semaContext(from: """
        class Receiver
        class Foreign
        class Choice { val action: Foreign.(Int) -> Int = { 1 } }
        fun Choice.action(value: Int): String = "function"

        val Receiver.operation: Foreign.(Int) -> Int get() = { 2 }
        fun Receiver.operation(vararg values: Int): String = "function"

        fun Receiver.lexical(action: (Int) -> Int): String = "unary"
        fun Receiver.lexical(action: (Int, Int) -> Int): String = "binary"

        fun test(choice: Choice, receiver: Receiver, foreign: Foreign) {
            val lexical: Receiver.((Int) -> Int) -> Int = { 3 }
            val memberValue: Int = choice.action(foreign, 1)
            val memberFunction: String = choice.action(1)
            val extensionValue: Int = receiver.operation(foreign, 1)
            val extensionFunction: String = receiver.operation(1)
            val boundValue: Int = receiver.lexical { x: Int -> x }
            val boundFunction: String = receiver.lexical { x: Int, y: Int -> x + y }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["action", "operation", "lexical"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
            let valueCalls = calls.compactMap { sema.bindings.callableValueCallBinding(for: $0) }
            let functionCalls = calls.compactMap { sema.bindings.callBinding(for: $0) }
            let value = try #require(valueCalls.first)
            #expect(valueCalls.count == 1, "\(name)")
            #expect(value.receiverArgumentOffset == 1, "\(name)")
            #expect((value.extensionCallableExpr != nil) == (name == "lexical"), "\(name)")
            let function = try #require(functionCalls.first)
            #expect(functionCalls.count == 1, "\(name)")
            let signature = try #require(sema.symbols.functionSignature(for: function.chosenCallee))
            #expect(signature.returnType == sema.types.stringType, "\(name)")
            if name == "lexical" {
                let parameter = try #require(signature.parameterTypes.first)
                guard case let .functionType(callback) = sema.types.kind(of: parameter) else {
                    Issue.record("Expected a function-type parameter")
                    return
                }
                #expect(callback.params.count == 2)
            }
        }
    }

    @Test
    func receiverPlacementAndLazyProbes() {
        func run(
            site: LeanParser.FunctionCallableSite = .memberProperty,
            hasReceiver: Bool = true, isNonNull: Bool = true,
            hasTypeArguments: Bool = false, hasLabels: Bool = false, hasSpread: Bool = false,
            parameters: Int = 1, inferredCount: Int, arguments: Int,
            dispatch: Bool = true, evidence: [LeanParser.FunctionCallableArgumentEvidence]
        ) -> (accepted: Bool, probes: [String]) {
            var probes: [String] = []
            let accepted = LeanParser.functionCallableAcceptsArgumentShape(
                site: site, hasReceiver: hasReceiver, isNonNull: isNonNull,
                hasTypeArguments: hasTypeArguments, hasLabels: hasLabels, hasSpread: hasSpread,
                parameterCount: parameters, inferredCount: inferredCount, argumentCount: arguments
            ) {
                probes.append("dispatch")
                return dispatch
            } argument: { index, explicit in
                probes.append("\(index):\(explicit)")
                return evidence[index]
            }
            return (accepted, probes)
        }

        let explicit = run(inferredCount: 2, arguments: 2, evidence: [.subtype, .signedIntegerLiteral(-128, parameter: .byte)])
        #expect(explicit.accepted)
        #expect(explicit.probes == ["0:true", "1:true"])

        let implicit = run(inferredCount: 1, arguments: 1, evidence: [.typeParameter])
        #expect(implicit.accepted)
        #expect(implicit.probes == ["dispatch", "0:false"])

        let incompatibleDispatch = run(inferredCount: 1, arguments: 1, dispatch: false, evidence: [])
        #expect(!incompatibleDispatch.accepted)
        #expect(incompatibleDispatch.probes == ["dispatch"])

        let explicitExtension = run(site: .extensionProperty, inferredCount: 2, arguments: 2,
                                    evidence: [.subtype, .compatibleCallableReference])
        #expect(explicitExtension.accepted)
        #expect(explicitExtension.probes == ["0:true", "1:true"])
        let missingExtensionReceiver = run(site: .extensionProperty, inferredCount: 1, arguments: 1, evidence: [])
        #expect(!missingExtensionReceiver.accepted)
        #expect(missingExtensionReceiver.probes.isEmpty)

        let boundValue = run(site: .boundValue, inferredCount: 1, arguments: 1, evidence: [.acceptsUnknownLambdaArity])
        #expect(boundValue.accepted)
        #expect(boundValue.probes == ["0:false"])

        let inferredArityMismatch = run(inferredCount: 3, arguments: 2, evidence: [])
        #expect(!inferredArityMismatch.accepted)
        #expect(inferredArityMismatch.probes.isEmpty)
        let explicitTypeArguments = run(hasTypeArguments: true, inferredCount: 2, arguments: 2, evidence: [])
        #expect(!explicitTypeArguments.accepted)
        #expect(explicitTypeArguments.probes.isEmpty)

        for (isNonNull, hasLabels, hasSpread) in [(false, false, false), (true, true, false), (true, false, true)] {
            let rejected = run(
                hasReceiver: false, isNonNull: isNonNull, hasLabels: hasLabels, hasSpread: hasSpread,
                inferredCount: 1, arguments: 1, evidence: []
            )
            #expect(!rejected.accepted)
            #expect(rejected.probes.isEmpty)
        }

        #expect(!run(inferredCount: 1, arguments: 1, evidence: [.signedIntegerLiteral(-129, parameter: .byte)]).accepted)
        #expect(run(inferredCount: 1, arguments: 1, evidence: [.unsignedIntegerLiteral(255, parameter: .ubyte)]).accepted)
        #expect(!run(inferredCount: 1, arguments: 1, evidence: [.unsignedIntegerLiteral(256, parameter: .ubyte)]).accepted)
        #expect(!run(inferredCount: 1, arguments: 1, evidence: [.signedIntegerLiteral(1, parameter: .ubyte)]).accepted)

        let rejectedArity = run(inferredCount: 2, arguments: 2, evidence: [.lambdaArity(actual: 0, expected: 2)])
        #expect(!rejectedArity.accepted)
        #expect(rejectedArity.probes == ["0:true"])
        #expect(run(inferredCount: 1, arguments: 1, evidence: [.lambdaArity(actual: 0, expected: 1)]).accepted)
        #expect(run(inferredCount: 1, arguments: 1, evidence: [.lambdaArity(actual: 2, expected: 2)]).accepted)
    }
}
#endif
