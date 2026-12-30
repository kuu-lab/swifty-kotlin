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
        ("val x = Array<Int>::class", true),
        ("val x = Array<String>::class.isInstance(arrayOf(\"x\"))", true),
        ("val x = Array<Array<Int>>::class", true),
        ("val x = Array<Int?>::class", true),
        ("val x = Array<Int>::class == Array<String>::class", true),
        ("val x = Array<Int>::class\nval y = 1", true),
        ("val x = foo<Int>(1)", true),
        ("val x = foo<Int> { 1 }", true),
        ("val x = 1 < 2 && 3 > 2", true),
        ("val x = a < b > c", true),
        ("val x = Array<>::class", false),
        ("val x = Array<Int>::", false),
        ("val x = 1<Int>::class", false),
        ("val x = make()<Int>::class", false),
        ("val x = Array<Int>::class.", false),
    ])
    func validatesJVMDirectGenericClassLiteralSuffix(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("val f = Box<String?>::get", true),
        ("val f = Box<List<String?>>::get", true),
        ("val f = Pair<String?, Int?>::first", true),
        ("val f = Box<Int>::get", true),
        ("val f = Box<String?>::`when`", true),
        ("val f = Box<String?>::get; val x = 1 < 2 && 3 > 2", true),
        ("val f = Array<Int?>::class", true),
        ("val f = foo<String?>(null)", true),
        ("val f = foo<String?> { null }", true),
        ("val f = Box<String?>::", false),
        ("val f = Box<String?>::1", false),
        ("val f = Box<>::get", false),
        ("val f = Box<String?,>::get", false),
        ("val f = 1<String?>::get", false),
        ("val f = make()<String?>::get", false),
        // The syntax grammar cannot distinguish a qualified classifier from
        // a value receiver. Sema still rejects the latter as a type receiver.
        ("val f = value.member<String?>::get", true),
        ("val f = Outer.Box<String?>::get", true),
        ("val f = pkg.Outer.Box<List<String?>>::get", true),
        ("val f = Outer.Box<String?>::", false),
        ("val f = Outer.Box<String?>::1", false),
        ("val f = Outer.Box<String?>::class", false),
        ("val f = value?.member<String?>::get", false),
        ("val f = make().member<String?>::get", false),
        ("val f = value[0].member<String?>::get", false),
        ("val f = Box<String?>::get.", false),
    ])
    func validatesJVMDirectGenericCallableReferenceSuffix(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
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

@Suite struct JVMOuterNullableGenericReferenceGrammarTests {
    @Test(arguments: [
        ("val f = Box<String>?::read", true),
        ("val f = Box<List<String?>>?::read", true),
        ("val f = Pair<String?, Int>?::first", true),
        ("val f = Box<String>?::`when`", true),
        ("val f = Box?::read", true),
        ("val f = Array<String?>::class", true),
        ("val f = box?.read", true),
        ("val f = box ?: other", true),
        ("val f = Box<String>?::", false),
        ("val f = Box<String>?::1", false),
        ("val f = Box<String>??::read", false),
        ("val f = Box<String>?\n::read", false),
        ("val f = Box<String>\n?::read", false),
        ("val f = Box<String>?::class", false),
        ("val f = Box<>?::read", false),
        ("val f = 1<String>?::read", false),
        ("val f = make()<String>?::read", false),
        ("val f = Outer.Box<String>?::read", false),
        ("val f = Box<String>?::read.", false),
    ])
    func validatesOuterNullableGenericMemberReferences(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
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

@Suite struct JVMBacktickedInfixGrammarTests {
    @Test(arguments: [
        ("fun f() = 1 combine 2", true),
        ("fun f() = 1 `combine` 2", true),
        ("fun f() = 1 `when` 2", true),
        ("fun f() = 1 `a b` 2", true),
        ("fun f() = 1 `downTo` 2", true),
        ("fun f() = 1 `step` 2", true),
        ("fun f() = 1 + 2 `combine` 3 * 4", true),
        ("fun f() = (1\n`combine` 2)", true),
        ("fun f() = 1`combine` 2", false),
        ("fun f() = 1 `combine`", false),
        ("fun f() = 1 `combine` +", false),
    ])
    func validatesEscapedInfixNames(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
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

#if canImport(Testing)
@Suite struct JVMControlFlowBodyLambdaGrammarTests {
    private func validates(_ source: String) -> Bool {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try? LexPhase().run(context)
        try? JVMSourceValidationPhase().run(context)
        return !context.diagnostics.hasError
    }

    private func accepts(_ source: String, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(validates(source), "expected JVM source validation to accept: \(source) (\(sourceLocation.fileID):\(sourceLocation.line))")
    }

    private func rejects(_ source: String, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(!validates(source), "expected JVM source validation to reject: \(source) (\(sourceLocation.fileID):\(sourceLocation.line))")
    }

    @Test(arguments: [
        ("fun f() = { a, b -> 0 }", true),
        ("fun f() = { a, b, -> 0 }", true),
        ("fun f() = { a, -> 0 }", true),
        ("fun f() = { a: Int, b: String, -> 0 }", true),
        ("fun f() = { a, (x, y), -> 0 }", true),
        ("fun f(x: Any) = when (x) { else -> { a, -> 0 } }", true),
        ("fun f() = { -> 0 }", true),
        ("fun f() = { , -> 0 }", false),
        ("fun f() = { , a -> 0 }", false),
        ("fun f() = { a,, -> 0 }", false),
        ("fun f() = { a,, b -> 0 }", false),
        ("fun f() = { a: , -> 0 }", false),
        ("fun f() = { a, b, }", false),
    ])
    func validatesTrailingCommaInLambdaParameterList(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    // kotlinc parses a control-flow body whose braces open with a lambda
    // signature (`{ p -> ... }`) as a lambda literal, not a block.
    @Test(arguments: [
        "typealias Index = (String) -> (() -> ByteArray)?\nfun indexFor(entry: Any): Index =\n    when (entry) {\n        is String -> { _ -> null }\n        is Int -> { path -> null }\n        else -> { _ -> null }\n    }",
        "fun f(x: Any) = when (x) { 1 -> { a -> a } else -> { _ -> 0 } }",
        "fun f(x: Any) = when (x) { is String -> { s: String -> s } else -> { -> 0 } }",
        "fun f(x: Any) = when (x) { 1 -> { a, b -> a } else -> { (a, b) -> a } }",
        "fun f(c: Boolean): (Int) -> Int = if (c) { x -> x + 1 } else { y -> y - 1 }",
        "fun f(xs: List<Int>) { for (x in xs) { y -> y } }",
        "fun f() { var i = 0\nwhile (i < 1) { x -> x }\ni++ }",
        "fun f(x: Any) = when (x) { else -> { x -> foo(x)\nbar(x) } }",
    ])
    func acceptsLambdaBodiesInControlFlow(source: String) {
        accepts(source)
    }

    @Test(arguments: [
        ("fun f() = { (a, b) -> 0 }", true),
        ("fun f() = { (a, b,) -> 0 }", true),
        ("fun f() = { (a,) -> 0 }", true),
        ("fun f() = { (_, b,) -> 0 }", true),
        ("fun f() = { (a, b,): Pair<Int, Int> -> 0 }", true),
        ("fun f() = { (a, b,), c -> 0 }", true),
        ("fun f(x: Any) = when (x) { else -> { (a, b,) -> 0 } }", true),
        ("fun f() = { () -> 0 }", false),
        ("fun f() = { (,) -> 0 }", false),
        ("fun f() = { (, a) -> 0 }", false),
        ("fun f() = { (a,, b) -> 0 }", false),
        ("fun f() = { (a,,) -> 0 }", false),
        ("fun f() = { (a, b) }", false),
    ])
    func validatesTrailingCommaInLambdaDestructuringGroup(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    // Brace bodies without a lambda signature stay blocks.
    @Test(arguments: [
        "fun f(x: Any) = when (x) { 1 -> { foo() } else -> { val y = 1 } }",
        "fun f(x: Any) = when (x) { 1 -> { foo { y -> y } } else -> emptyMap() }",
        "fun f(x: Any) = when (x) { 1 -> { x } else -> { null } }",
    ])
    func stillAcceptsBlockBodies(source: String) {
        accepts(source)
    }

    @Test(arguments: [
        ("fun f(iterator: Iterator<Int>) { for (x in iterator); println(iterator.index) }", true),
        ("fun f() { var i = 0; while (i++ < 5); println(i) }", true),
        ("fun f() { for (x in xs); while (true); done() }", true),
        ("fun f() { while (true) for (x in xs); done() }", true),
        ("fun f() { for (x in xs) while (true); done() }", true),
        ("fun f() { do { while (false); } while (false); }", true),
        ("fun f() { while (ok) work(); for (x in xs) { work() } }", true),
        ("fun f() { while (); }", false),
        ("fun f() { while (true; }", false),
        ("fun f() { for (x in ); }", false),
        ("fun f() { for (x xs); }", false),
        ("fun f() { for (x: in xs); }", false),
    ])
    func validatesExplicitSemicolonLoopBodies(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // A parameter needs a type after ':'.
        "fun f(x: Any) = when (x) { else -> { s: -> s } }",
        // A lambda signature must be closed by '->'.
        "fun f(x: Any) = when (x) { else -> { a, b } }",
        // The lambda body must be terminated.
        "fun f(x: Any) = when (x) { else -> { a -> a ",
    ])
    func rejectsInvalidLambdaBodies(source: String) {
        rejects(source)
    }

    @Test(arguments: [
        "fun f() = if (true) { x: @Ann(\"x\" + \"y\") String -> x } else { -> null }",
        "fun f() = if (true) { (a, b): Pair<Int, Int> -> a } else { (x, y) -> y }",
        "fun f() { while (true) { ; work(); ; break; } }",
        "fun f() { class Local {}; tailrec fun local(n: Int): Int = n; local(0) }",
        "class C : I by delegate(factory { x -> x }, named = value,) { fun f() {} }",
    ])
    func preservesSignatureRollbackModifiersAndNestedArguments(source: String) {
        accepts(source)
    }

    @Test(arguments: [
        ("fun f() = if (true) { a, b } else { 0 }", ","),
        ("fun f() = if (true) { a: -> a } else { 0 }", ":"),
        ("fun f() { call(named = ) }", ") }"),
    ])
    func preservesFailureToken(source: String, marker: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        let diagnostic = try #require(context.diagnostics.diagnostics.first { $0.code == "KSWIFTK-JVM-0001" })
        let position = try #require(source.range(of: marker))
        #expect(diagnostic.primaryRange?.start.offset == source.utf8.distance(from: source.utf8.startIndex, to: position.lowerBound))
    }
}

@Suite struct JVMForLoopVariableGrammarTests {
    private func validates(_ source: String) -> Bool {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try? LexPhase().run(context)
        try? JVMSourceValidationPhase().run(context)
        return !context.diagnostics.hasError
    }

    private func accepts(_ source: String, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(validates(source), "expected JVM source validation to accept: \(source) (\(sourceLocation.fileID):\(sourceLocation.line))")
    }

    private func rejects(_ source: String, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(!validates(source), "expected JVM source validation to reject: \(source) (\(sourceLocation.fileID):\(sourceLocation.line))")
    }

    @Test(arguments: [
        "fun f(xs: List<String>) { for (x in xs) { println(x) } }",
        "fun f(xs: List<String>) { for (x: String in xs) { println(x) } }",
        "fun f(xs: List<String>) { for (_item: String in xs) { println(_item) } }",
        "fun f(xs: List<List<Int>>) { for (x: List<Int> in xs) { println(x.sum()) } }",
        "fun f(xs: List<Map<String, Int>?>) { for (x: Map<String, Int>? in xs) { println(x) } }",
        "fun f(xs: List<IntArray>) { for (x: IntArray in xs) { println(x.size) } }",
        "fun f(xs: List<Pair<String, Int>?>) { for (x: Pair<String, Int>? in xs) { } }",
        "fun f(xs: List<Pair<String, Int>>) { for (p: Pair<String, Int> in xs) { println(p.first) } }",
        "fun f(xs: List<kotlin.collections.Map.Entry<String, Int>>) { for (e: kotlin.collections.Map.Entry<String, Int> in xs) { } }",
        "fun f(xs: List<String>) { for (x: String in xs) for (y: Int in 1..3) { println(x + y) } }",
        "fun f(xs: Map<String, Int>) { for ((k, v) in xs) { println(k + v) } }",
        "fun f(xs: Map<String, Int>) { for ((k, v) in xs) { for (x: String in xs.keys) { println(x) } } }",
        "fun f(xs: List<Pair<String, Int>>) { for ((k: String, v) in xs) { println(k) } }",
        "fun f(xs: List<Pair<String, Int>>) { for ((k, v: Int) in xs) { println(v) } }",
        "fun f(xs: List<Pair<Map<String, Int>?, Int>>) { for ((k: Map<String, Int>?, v: Int) in xs) { println(v) } }",
        "fun f(xs: List<Pair<String, Int>>) { for ((k: String, v: Int,) in xs) { println(k + v) } }",
        "fun f(xs: List<String>) {\n    for (x: String in xs) {\n        println(x)\n    }\n}",
    ])
    func acceptsTypedAndUntypedLoopVariables(source: String) {
        accepts(source)
    }

    @Test(arguments: [
        ("fun f() { for (i in 1..3) {} }", true),
        ("fun f() { for (@Suppress(\"p\") i in 1..3) { i } }", true),
        ("fun f() { for (@A i: Int in 1..3) {} }", true),
        ("fun f() { for (@A @B(\"text\") i in xs) {} }", true),
        ("fun f() { for (@pkg.A(1) `when` in xs) {} }", true),
        ("fun f() { for ((a, b) in xs) {} }", true),
        ("fun f() { for (@(1) i in xs) {} }", false),
        ("fun f() { for (@field:A i in xs) {} }", false),
        ("fun f() { for (@A in xs) {} }", false),
        ("fun f() { for (@A i: in xs) {} }", false),
        ("fun f() { for (@A i, j in xs) {} }", false),
        ("fun f() { for (@A(1 i in xs) {} }", false),
    ])
    func validatesAnnotationsOnSimpleLoopVariables(source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(ctx)
        try JVMSourceValidationPhase().run(ctx)
        #expect(ctx.diagnostics.hasError == !accepted, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // kotlinc: a for-loop variable cannot be declared with 'val' or 'var'.
        "fun f(xs: List<Int>) { for (val x: Int in xs) { println(x) } }",
        "fun f(xs: List<Int>) { for (var x in xs) { println(x) } }",
        // kotlinc: a loop variable needs a type after ':'.
        "fun f(xs: List<Int>) { for (x: in xs) { println(x) } }",
        "fun f(xs: List<Int>) { for (x: ) { println(x) } }",
        // kotlinc: a loop variable is a single name; a comma ends the header.
        "fun f(xs: List<Int>) { for (x: Int, y in xs) { println(x) } }",
        "fun f(xs: List<Int>) { for ((k, v) in xs) { for (x: String, y in xs) { println(x) } } }",
        "fun f(xs: List<Pair<String, Int>>) { for ((k:, v) in xs) { println(k) } }",
        "fun f(xs: List<Pair<String, Int>>) { for ((k, v:) in xs) { println(v) } }",
    ])
    func rejectsInvalidLoopVariables(source: String) {
        rejects(source)
    }
}

@Suite struct JVMTryFinallyChainingGrammarTests {
    @Test(arguments: [
        "fun main() { try { work() } finally { cleanup() }.also { save(it) } }",
        "fun main() { try { work() } catch (e: Exception) { 0 }.also { save(it) } }",
        "fun main() { try { work() } catch (e: Exception) { 0 } finally { cleanup() }.let { it * 2 } }",
        "fun main() { val saved = try { work() } finally { cleanup() }.also { it } }",
        "fun main() { try { work() } finally { cleanup() } }",
        "fun main() { try { work() } catch (e: Exception) { recovery() } finally { cleanup() } }",
        "fun main() { println(try { 1 } finally { 2 } + 3) }",
    ])
    func acceptsTryExpressionsWithPostfixChaining(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { try { work() } }",
        "fun main() { try { work() } catch { 0 } }",
        "fun main() { try { work() } finally { } garbage }",
    ])
    func rejectsInvalidTryExpressions(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }
}
#endif
