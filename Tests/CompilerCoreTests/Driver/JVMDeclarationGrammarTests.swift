#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct JVMAnnotatedSourceGrammarTests {
    @Test(arguments: [
        "fun value(): Int = @Suppress(\"UNUSED\") -7 + 9",
        "fun value(flag: Boolean): Int = if (flag) @A { 3 } else @B { 4 }",
        "fun value(flag: Boolean): Int = when { flag -> @A { 3 }; else -> 4 }",
        "fun value(): Int = @A @B() (1 + 2)",
        "fun value(): Int = ++@A counter",
        "fun value(): Int = @A items[1]",
        "fun value(value: @UnsafeVariance T) {}",
        "fun value(value: List<@A out String>) {}",
        "fun value() { @A val x: Int = 1; println(x) }",
        "fun value() { val x = object { @A val y = 1 }; println(x.y) }",
    ])
    func preservesExpressionTypeAndLocalDeclarationAnnotations(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func acceptsGenericAnnotationApplications() throws {
        let context = makeContextFromSource("""
        annotation class TA<T>
        annotation class TB<T, U>
        @TA<Int> class C {
            @TA<String> fun f(@TA<Boolean> x: Int): Int = x
            @TA<Long> val p: Int = 1
        }
        @TB<Int, List<String>> fun top() {}
        @TA<List<List<Int>>> class Nested
        annotation class Flag(val value: Boolean)
        @TA<@Flag(2 > 1) Int> class ComparisonInTypeArgument
        """, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun value(): Int = @",
        "fun value(): Int = @A",
        "fun value(): Int = @A(1",
        "fun value(value: @A) {}",
        "fun value(flag: Boolean): Int = if (flag) @A else 1",
    ])
    func rejectsIncompleteAnnotatedOperands(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }
}

@Suite struct JVMConstructorPropertiesGrammarTests {
    @Test(arguments: [
        "class Validator(private vararg val values: Int)",
        "class Validator(private val prefix: String, private vararg val values: Int)",
        "class Validator(vararg private val values: Int)",
        "class Validator(internal vararg var values: Int)",
        "annotation class A\nclass Validator(@A private vararg val values: Int)",
        "annotation class A\nclass Validator(@A vararg private val values: Int)",
    ])
    func acceptsPrimaryConstructorPropertyModifierOrders(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "class Validator(private vararg val)",
        "class Validator(private val vararg values: Int)",
        "class Validator(vararg val values)",
        "class Validator(vararg)",
    ])
    func rejectsMalformedPrimaryConstructorPropertyPrefixes(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }

    @Test(arguments: [
        "annotation class A\nclass Validator(private vararg @A val values: Int)",
        "annotation class A\nclass Validator(private @A vararg val values: Int)",
        "annotation class A\nclass Validator(vararg @A private val values: Int)",
    ])
    func rejectsPrimaryConstructorPropertyAnnotationsAfterModifiers(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }
}

@Suite struct JVMContextFunctionTypeGrammarTests {
    @Test(arguments: [
        """
        typealias Handler = context(String) () -> String
        fun main() {
            val f: Handler = context(a: String) fun() = a
            println(f("O"))
        }
        """,
        "fun take(f: context(String, Int) suspend (String) -> String) { println(f) }",
        "fun take(f: suspend context(String) (Int) -> String) { println(f) }",
        "fun take(f: context(String) List<Int>.() -> String) { println(f) }",
        "fun take(f: context(String) String?.() -> Int) { println(f) }",
        "fun take(f: context(String) (List<Int>?).() -> String) { println(f) }",
        "fun take(f: context(String) (String)?.() -> String) { println(f) }",
        "fun take(f: context(String) (String)? .() -> String) { println(f) }",
        "fun take(f: suspend context(String) (List<Int>?).() -> String) { println(f) }",
        """
        class Outer<T> { inner class Inner }
        fun take(f: context(String) Outer<Int>.Inner.() -> Unit) { println(f) }
        """,
        "fun take(f: (context(String) () -> String)?) { println(f) }",
        "fun take(f: List<context(Map<String, Int>) () -> String>) { println(f) }",
        "fun take(f: context((String, Int) -> String, List<Int?>) () -> String) { println(f) }",
    ])
    func acceptsContextualFunctionTypes(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun take(f: context() () -> String) { println(f) }",
        "fun take(f: context(String)) { println(f) }",
        "fun take(f: context(String) String) { println(f) }",
    ])
    func rejectsMalformedContextualFunctionTypes(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        assertExpectedDiagnostics([.error("KSWIFTK-JVM-0001")], in: context)
    }
}

/// JVM source grammar coverage for property accessors, including the
/// explicit getter return type (`val x get(): Int = 1`) that kotlinc accepts
/// and uses for property type inference.
@Suite struct JVMPropertyAccessorGrammarTests {
    @Test(arguments: [
        "val x get(): Int = 1",
        "val x get(): Int { return 1 }",
        "class A { val x get(): Int = 1 }",
        "class A { val x get(): Int { return 1 } }",
        "class A { val x: Int get(): Int = 1 }",
        "class A { var x: Int get(): Int = 1 set(value) { field = value } }",
        "val s get(): String? = null",
        "val f get(): () -> Unit = {}",
        "val g get(): List<Int> = emptyList()",
        "class A { val x get(): @Suppress(\"UNCHECKED_CAST\") Int = 1 }",
    ])
    func acceptsGetterReturnTypes(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // A getter return type requires a parameter list and a type.
        "val x get(): = 1",
        "val x get() :",
        // Setter parameter types stay inside the parameter list; a colon
        // after `set(value)` is not a return type.
        "var x: Int get() = 1 set(value): Unit { field = value }",
    ])
    func rejectsMalformedAccessorReturnTypes(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError)
    }

    @Test(arguments: [
        // Getters cannot declare parameters; only setters take the value.
        "val x get(unused: Int): Int = 1",
        "class A { val x get(unused: Int) { return 1 } }",
        "class A { val x get(unused: Int): Int { return 1 } }",
    ])
    func rejectsGetterParameters(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try JVMSourceValidationPhase().run(context)
        try BuildASTPhase().run(context)
        #expect(context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "val x get() = 1",
        "class A { val x: Int get() = 1 }",
        "class A { var x: Int = 0 get() = field set(value) { field = value } }",
    ])
    func acceptsParameterlessAccessors(source: String) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try JVMSourceValidationPhase().run(context)
        try BuildASTPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}
#endif
