#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct JVMAnonymousFunctionGrammarTests {
    @Test(arguments: [
        "fun value() { val f = fun(x: Int): Int { return x + 1 } }",
        "fun value() { fun recursive(n: Int): Int { return recursive(n - 1) }; println(recursive(3)) }",
        "fun value() { fun <T> same(x: T): T = x }",
        "fun value() { val f = fun Int.(): String { return \"OK\" } }",
        "fun value() { val f = fun Int?.(): Int { return 1 } }",
        "fun value() { val f = fun List<Int>.(): Int { return size } }",
        "fun value() { consume(fun(x): Int { return x }) }",
        "fun value() { consume(fun(x: Int) { println(x) }) }",
        "fun value() { val f = context(a: String) fun(y: String): String = a + y }",
        "fun value() { val f = context(a: String) fun String.() = this + a }",
        "fun value() { val f = context(a: String, b: Int) fun(): String { return a + b } }",
        "fun context() {}\nfun value() { val x = context()\nfun named() {}\nnamed() }",
    ])
    func acceptsAnonymousBodiesAndReceivers(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun value() { val f = fun(x: Int) }",
        "fun value() { fun named(x) = x }",
        "fun value() { val f = fun(x: Int): Int }",
        "fun value() { val f = fun named(x: Int): Int = x }",
        "fun value() { val f = fun Int(x: Int): Int = x }",
        "fun value() { val f = fun(x: Int = 1): Int = x }",
        "fun value() { val f = fun(x: Int): Int { return x }",
    ])
    func rejectsInvalidAnonymousFunctions(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }
}

@Suite struct JVMGenericTrailingLambdaGrammarTests {
    @Test(arguments: [
        "fun main() { consume<Int> { 1 } }",
        "fun main() { consume<Int, String> { \"value\" } }",
        "fun main() { receiver.consume<Int> { 1 } }",
        "fun main() { consume<Int> label@ { return@label 1 } }",
        "fun main() { consume<Int>() label@ { return@label 1 } }",
        "fun main() { consume<Int> { return@consume 1 } }",
        "fun main() { consume<Int> { return 1 } }",
        "fun main() { println(1 < 2); println(3 > 2); println(1 < 2 && 3 > 2) }",
    ])
    func acceptsExplicitArgumentsAndComparisonControls(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { consume<> { 1 } }",
        "fun main() { consume<Int,> { 1 } }",
        "fun main() { consume<Int> { 1 }",
        "fun main() { consume<Int> }",
        "fun main() { consume<Int> label@ 1 }",
    ])
    func rejectsIncompleteCallSuffixes(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }
}

@Suite struct JVMQualifiedSuperGrammarTests {
    @Test(arguments: [
        "fun main() { super@Outer.call() }",
        "fun main() { super<Base>@Outer.call() }",
        "fun main() { run { super@Outer.call() } }",
        "class Outer { fun call() { super@Outer.call() } }",
    ])
    func acceptsQualifiedSuperLabels(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { super@ { 1 } }",
        "fun main() { super@1.call() }",
        "fun main() { super@Outer. }",
        "fun main() { super<Base>@ }",
    ])
    func rejectsMalformedQualifiedSuperLabels(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }
}

@Suite struct JVMThisLabelNewlineGrammarTests {
    // A newline before `@` starts an annotation on the next declaration, never a
    // label on the preceding `this` / `return` / `break` / `continue`. Compose's
    // ui-geometry sources rely on this (`= size * this` followed by
    // `@Stable fun Size.toRect()`), and kotlinc accepts all of these.
    @Test(arguments: [
        "class C { fun f(): C = this\n@Deprecated(\"x\") fun g(): Int = 1 }",
        "class C { val x: C get() = this\n@Suppress(\"x\") fun g(): Int = 1 }",
        "class C { fun f(): C { return this\n@Deprecated(\"x\") fun g(): Int = 1 } }",
        "fun f() { return\n@Suppress(\"x\") fun g() {} }",
        "fun f() { while (true) { break\n@Suppress(\"x\") fun g() {} } }",
        "fun f() { while (true) { continue\n@Suppress(\"x\") fun g() {} } }",
        "operator fun Float.times(s: Int) = s * this\n@Deprecated(\"x\") fun g(): Int = 1",
    ])
    func acceptsAnnotationAfterNewlineFollowingThisLikeKeyword(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "class C { fun f(): C = this@C\n@Deprecated(\"x\") fun g(): Int = 1 }",
        "fun f() { l@ while (true) { break@l\n@Suppress(\"x\") fun g() {} } }",
        "fun f() { return@f\n@Suppress(\"x\") fun g() {} }",
    ])
    func acceptsSameLineLabelsUnchanged(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite struct JVMNewlineContinuationGrammarTests {
    @Test(arguments: [
        ("&&", "true"),
        ("||", "false"),
        ("?:", "2"),
        ("as", "Any"),
    ])
    func acceptsLeadingContinuation(op: String, operand: String) throws {
        let context = makeContextFromSource("fun f() { val x = value\n\(op) \(operand) }", emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func rejectsLeadingMultiplication() throws {
        let context = makeContextFromSource("fun f() { val x = 1\n* 2 }", emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        assertExpectedDiagnostics([.error("KSWIFTK-JVM-0001")], in: context)
    }
}
#endif
