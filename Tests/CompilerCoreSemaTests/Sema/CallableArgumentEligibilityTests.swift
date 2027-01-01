@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

#if canImport(Testing)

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

}

@Suite
struct SamCallArgumentEligibilityTests {

    @Test
    func selectsSamOverloadUsingTheOverflowVarargElementType() throws {
        _ = try semaContext(from: """
        fun interface IntAction { fun run(value: Int): Int }
        fun interface TextAction { fun run(value: String): String }

        fun choose(action: TextAction, vararg values: String): String = action.run("")
        fun choose(action: IntAction, vararg values: Int): Int = action.run(1)

        fun intResult(): Int = choose({ it }, 1, 2)
        fun textResult(): String = choose({ it }, "a", "b")
        """, includeStdlib: false)
    }

    @Test
    func incompatibleSiblingsKeepTheOrdinaryOverloadDiagnostic() throws {
        _ = try semaContext(from: """
        fun interface Action { fun run(): Int }

        fun choose(value: String, action: Action): Int = action.run()
        fun choose(value: Int, action: Action): Int = action.run()
        fun call(): Int = choose(true) { 1 }
        """, expecting: [.error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch.")],
             includeStdlib: false)
    }

    @Test
    func soleCandidateKeepsContextForOtherArguments() throws {
        _ = try semaContext(from: """
        fun interface Action { fun run(): Int }

        fun choose(value: Byte, action: Action): Int = action.run()
        fun call(): Int = choose(42) { 1 }
        """, includeStdlib: false)
    }
}
#endif

@Suite
struct CallableValueMissingArgumentTests {

    @Test
    func missingArgumentOnFunctionTypedValueUsesSynthesizedName() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val f: (Int) -> Unit = { }
            f()
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'p1'."
        }
        #expect(found, "Expected SEMA-0480 for missing function-value argument, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func missingSecondArgumentOnFunctionTypedValue() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val g: (Int, String) -> Unit = { _, _ -> }
            g(1)
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'p2'."
        }
        #expect(found, "Expected SEMA-0480 for second missing function-value argument, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func aritySatisfiedCallOnFunctionTypedValueIsAccepted() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val f: (Int) -> Unit = { }
            f(1)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0480" }
        #expect(!found, "Unexpected SEMA-0480 for arity-satisfied function-value call, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func missingArgumentOnCallableReferenceKeepsSynthesizedName() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun two(a: Int, b: String) = "$a $b"

        fun main() {
            val h = ::two
            h(1)
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'p2'."
        }
        #expect(found, "Expected SEMA-0480 for missing callable-reference argument, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func missingArgumentOnOrdinaryCallReportsDeclaredName() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun two(a: Int, b: String) = "$a $b"

        fun main() {
            two(b = "x")
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'a'."
        }
        #expect(found, "Expected SEMA-0480 naming the missing parameter, got: \(diagnostics.diagnostics.map(\.code))")
    }
}

private func compileAndCollectDiagnostics(_ source: String) throws -> DiagnosticEngine {
    var result: DiagnosticEngine?
    try withTemporaryFile(contents: source) { path in
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try runSema(ctx)
        result = ctx.diagnostics
    }
    return try requireTestValue(result, "Expected diagnostics after Sema")
}

@Suite
struct ReceiverExpressionArgsFunctionValueTests {
    @Test
    func parenthesizedFunctionValuesAcceptExplicitReceiverCalls() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun make(f: Int.(Int) -> Unit): Int.(Int) -> Unit = f

        fun main() {
            val fn: Int.(Int) -> Unit = { _ -> }
            1.(fn)(2)
            1.(make { _ -> })(2)
        }
        """)

        #expect(!diagnostics.hasError, "Got: \(diagnostics.diagnostics)")
    }

    @Test(arguments: [
        """
        class Text

        fun main() {
            val fn: Text.(Int) -> Unit = {}
            1.(fn)(2)
        }
        """,
        """
        class Text

        fun main() {
            val fn: Int.(Text) -> Unit = {}
            1.(fn)(2)
        }
        """,
        """
        fun main() {
            val fn: Int.(Int, Int) -> Unit = { _, _ -> }
            1.(fn)(2)
        }
        """,
        """
        fun main() {
            val fn: (Int, Int) -> Unit = { _, _ -> }
            1.(fn)(2)
        }
        """,
    ])
    func inapplicableFunctionTypesAreRejected(source: String) throws {
        let diagnostics = try compileAndCollectDiagnostics(source)

        #expect(diagnostics.hasError, "Expected the receiver, argument type, or arity mismatch to be rejected")
    }
}
