#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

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

    @Test(arguments: ["\n", "\r\n", ";", " ", ""])
    func declarationSeparatorsUseRelativeOffsetsForSlicedSource(separator: String) throws {
        let source = "fun first() {}" + separator + "fun second() {}"
        let normal = Data(source.utf8)
        let padding = String(repeating: "p", count: 64)
        let sliced = Data((padding + source + "tail").utf8).dropFirst(64).dropLast(4)
        #expect(sliced.startIndex != 0)

        func validate(_ bytes: Data) throws -> [Diagnostic] {
            let context = makeCompilationContext(inputs: ["source.kt"], emit: .jvmJar, includeStdlib: false)
            let file = context.sourceManager.addFile(path: "source.kt", contents: bytes)
            #expect(context.sourceManager.contents(of: file).startIndex == bytes.startIndex)
            // Lex identical zero-based bytes so this tests the validator independently of lexer ingress.
            let tokens = KotlinLexer(file: file, source: normal, interner: context.interner,
                                     diagnostics: context.diagnostics).lexAll()
            context.storeLexResults(allTokens: Array(tokens.dropLast()), tokensByFile: [(file, tokens)])
            try JVMSourceValidationPhase().run(context)
            return context.diagnostics.diagnostics
        }
        let expected = try validate(normal)
        #expect(try validate(sliced) == expected)
        let valid = separator == "\n" || separator == "\r\n" || separator == ";"
        #expect(expected.map(\.code) == (valid ? [] : ["KSWIFTK-JVM-0001"]))
    }

    @Test
    func validationPreservesUserFileOrderAndSkipsBundledDeclarations() throws {
        let context = makeCompilationContext(inputs: ["first.kt", "last.kt"], emit: .jvmJar, includeStdlib: false)
        let source = Data("val x =".utf8)
        let first = context.sourceManager.addFile(path: "first.kt", contents: source)
        let bundled = context.sourceManager.addFile(path: "bundled.kt", contents: source, origin: .residualStdlib)
        let last = context.sourceManager.addFile(path: "last.kt", contents: source)
        let tokens = [last, bundled, first].map { file in
            (file, KotlinLexer(file: file, source: source, interner: context.interner,
                               diagnostics: context.diagnostics).lexAll())
        }
        context.storeLexResults(allTokens: tokens.flatMap { Array($0.1.dropLast()) }, tokensByFile: tokens)
        try JVMSourceValidationPhase().run(context)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.map(\.code) == ["KSWIFTK-JVM-0001", "KSWIFTK-JVM-0001"])
        #expect(diagnostics.compactMap { $0.primaryRange?.start.file } == [first, last])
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

@Suite struct JVMTypeParameterTrailingCommaGrammarTests {
    @Test(arguments: [
        ("fun <T> f(x: T): T = x", true),
        ("fun <T,> f(x: T): T = x", true),
        ("fun <T : Any,> f(x: T): T = x", true),
        ("fun <T, U,> f(x: T): T = x", true),
        ("class Box<T,> {}", true),
        ("interface Store<K : Any,> {}", true),
        ("typealias Boxed<T,> = List<T>", true),
        ("fun <> f(x: Int) = x", false),
        ("fun <,T> f(x: T) = x", false),
        ("fun <T,,U> f(x: T) = x", false),
        ("fun <T,,> f(x: T) = x", false),
        ("fun <T, f(x: T) = x", false),
    ])
    func acceptsSingleTrailingTypeParameterComma(source: String, valid: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.diagnostics.map(\.code) == (valid ? [] : ["KSWIFTK-JVM-0001"]))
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
        ("class Box<T> where T : Any", true),
        ("class Box<T> where T : Comparable<Pair<T, String>>, T : Marker", true),
        ("class Box<T>(val value: T) where T : Any { fun read(): T = value }", true),
        ("interface Box<T> where T : Marker { fun read(): T }", true),
        ("class Box<T> : Base<T>() where T : Any {}", true),
        ("class Box<T>(val value: T) : Base<T> by value where T : Base<T> {}", true),
        ("class Box<T>\nwhere T : Any\nclass Next", true),
        ("class Box<T> where", false),
        ("class Box<T> where T", false),
        ("class Box<T> where T :", false),
        ("class Box<T> where , T : Any", false),
        ("class Box<T> where T : Any,, T : Marker", false),
        ("class Box where T : Any", false),
        ("object Box where T : Any {}", false),
        ("enum class Box<T> where T : Any { Entry }", false),
    ])
    func validatesGenericClassWhereConstraints(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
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

@Suite struct JVMTypeReferenceTrailingCommaGrammarTests {
    @Test(arguments: [
        ("fun take(x: List<Int>) {}", true),
        ("fun take(x: List<Int,>) {}", true),
        ("fun take(x: Map<String, Int,>) {}", true),
        ("fun take(x: List<*,>) {}", true),
        ("fun take(x: MutableList<in Int,>) {}", true),
        ("fun take(x: MutableList<out Int,>) {}", true),
        ("class Outer<T>\nfun take(x: Map<Outer<Int,>, Map<*, String,>,>) {}", true),
        ("class Outer<T> { inner class Inner<U> }\nfun take(f: context(String) Outer<Int,>.Inner<String,>.() -> Unit) {}", true),
        ("fun take(x: List<>) {}", false),
        ("fun take(x: List<,Int>) {}", false),
        ("fun take(x: List<Int,,String>) {}", false),
        ("fun take(x: List<Int,,>) {}", false),
        ("fun take(x: List<out,>) {}", false),
        ("fun take(x: List<Int,) {}", false),
        ("fun main() { consume<Int,> { 1 } }", true),
        ("fun main() { identity<String,>(\"x\") }", true),
        ("fun main() { consume<List<Int>,> { listOf(2) }.size }", true),
        ("fun main() { consume<,Int> { 1 } }", false),
        ("fun main() { consume<Int,,> { 1 } }", false),
        ("fun main() { consume<> { 1 } }", false),
    ])
    func acceptsSingleTrailingTypeReferenceArgumentComma(source: String, valid: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.diagnostics.map(\.code) == (valid ? [] : ["KSWIFTK-JVM-0001"]))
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

@Suite struct JVMDefinitelyNonNullTypeGrammarTests {
    @Test(arguments: [("Any", true), ("`Any`", true), ("String", false), ("`String`", false)])
    func acceptsOnlyAnyMarkerWithEitherIdentifierSpelling(marker: String, valid: Bool) throws {
        let source = "fun <T> keep(x: T & \(marker)): T & \(marker) = x"
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.map(\.code) == (valid ? [] : ["KSWIFTK-JVM-0001"]))
        if !valid {
            let range = try #require(diagnostics.first?.primaryRange)
            #expect(String(context.sourceManager.slice(range)) == marker)
        }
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
        ("var x: Int = 0 set(value) { field = value }", true),
        ("var x: Int = 0 set(value,) { field = value }", true),
        ("var x: Int = 0 set(value: Int,) { field = value }", true),
        ("class C { var x: Int = 0 set(out,) { field = out } }", true),
        ("class C { var x: Int = 0 set(value: Int) { field = value } }", true),
        ("class C { var x: Int = 0 private set }", true),
        ("var x: Int = 0 set() { field = 1 }", false),
        ("var x: Int = 0 set(,) { field = 1 }", false),
        ("var x: Int = 0 set(,value) { field = value }", false),
        ("var x: Int = 0 set(value,,) { field = value }", false),
        ("var x: Int = 0 set(value,other) { field = value }", false),
        ("var x: Int = 0 set(value:, ) { field = value }", false),
    ])
    func validatesSetterParameterTrailingComma(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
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

@Suite struct JVMNamedContextParameterGrammarTests {
    @Test(arguments: [
        ("context(a: String) fun f(): String = a", true),
        ("context(a: String,) fun f(): String = a", true),
        ("context(a: String, b: Int,) fun f() {}", true),
        ("val f = context(a: String,) fun(): String = a", true),
        ("fun demo() { val f = context(a: String,) fun(y: String): String = a + y }", true),
        ("context(,a: String) fun f() {}", false),
        ("context(a: String,, b: Int) fun f() {}", false),
        ("context(a: String,,) fun f() {}", false),
        ("context(a, ) fun f() {}", false),
        ("context(a: String, fun f() {}", false),
        ("val f = context(a: String,,) fun(): String = a", false),
    ])
    func acceptsSingleTrailingNamedContextParameterComma(source: String, valid: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.diagnostics.map(\.code) == (valid ? [] : ["KSWIFTK-JVM-0001"]))
    }
}

/// Regression tests for an empty type annotation after `:` (e.g. `val x: = 1`).
/// kotlinc rejects these; previously the empty token list silently collapsed to
/// "no explicit type" and the malformed source was accepted.
@Suite struct EmptyTypeAnnotationTests {

    /// Frontend without the bundled stdlib: these tests only need Lex through
    /// BuildAST diagnostics, so unresolved stdlib names are never reached.
    private static func frontendContext(from source: String) -> CompilationContext {
        let fakePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [fakePath], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: [
        "val x: = 1",
        "fun f(a: = 1) {}",
        "fun f(): = 1",
        "fun main() { val y: = 2 }",
        "val x: by lazy { 1 }",
        "fun main() { try {} catch (e: ) {} }",
        "fun <T: > f() {}",
        "class C :",
        "fun main() { for (x: in listOf(1)) {} }",
        "var p: Int = 0\n    set(v:) {}",
        "val q: Int\n    get(): = 1",
        "val q: Int get(): = 1",
        "fun main() { val f = { x: -> x } }",
        "fun <T> f() where T: {}",
    ])
    func emptyTypeAnnotationIsRejected(source: String) throws {
        let ctx = Self.frontendContext(from: source)
        try runFrontend(ctx)

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0020" && $0.severity == .error
        })
    }

    @Test(arguments: [
        "val value: Int? = null",
        "fun f(value: Int?) {}",
        "fun f(): Int = 1",
        "val x: Int by lazy { 1 }",
        "val x: Int\n    get() = 1",
        "val x: Int\n    get(): Int = 1",
        "var p: Int = 0\n    get() = field\n    set(v: Int) { field = v }",
        "fun main() { val f = { x: Int -> x }; f(1) }",
        "fun main() { for (x: Int in listOf(1)) {} }",
        "fun main() { try {} catch (e: Exception) {} }",
        "fun <T: Comparable<T>> f() {}",
        "fun <T> f() where T: Comparable<T> {}",
    ])
    func validTypeAnnotationIsAccepted(source: String) throws {
        let ctx = Self.frontendContext(from: source)
        try runFrontend(ctx)

        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0020" })
        #expect(!ctx.diagnostics.hasError)
    }
}

@Suite struct JVMLocalDestructuringGrammarTests {
    @Test(arguments: [
        ("fun f(pair: Pair<Int, Int>) { val (a, b) = pair }", true),
        ("fun f(pair: Pair<Int, Int>) { val (a, b,) = pair }", true),
        ("fun f(pair: Pair<Int, Int>) { var (a, b,) = pair }", true),
        ("fun f(pair: Pair<Int, Int>) { val (a,) = pair }", true),
        ("fun f(pair: Pair<Int, Int>) { val (_, b,) = pair }", true),
        ("fun f(pair: Pair<Int, Int>) { val (a, b,) = pair; consume(b) }", true),
        ("fun f(pair: Pair<Int, Int>) { val () = pair }", false),
        ("fun f(pair: Pair<Int, Int>) { val (,) = pair }", false),
        ("fun f(pair: Pair<Int, Int>) { val (, a) = pair }", false),
        ("fun f(pair: Pair<Int, Int>) { val (a,, b) = pair }", false),
        ("fun f(pair: Pair<Int, Int>) { val (a,,) = pair }", false),
        ("fun f() { val (a, b,) }", false),
    ])
    func validatesLocalDestructuringTrailingComma(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }
}

/// OpenAPI-generated models annotate constructor properties with
/// `@SerialName(value = "id")`. The parameter modifier check scanned the
/// annotation's argument list and reported the named argument `value` as the
/// `value` modifier: "modifier 'value' is not applicable to 'value parameter'".
@Suite
struct ParameterAnnotationNamedArgumentTests {
    @Test
    func annotationArgumentsAreNotParameterModifiers() throws {
        _ = try semaContext(from: """
            annotation class Label(val value: String)

            class Item(
                @Label(value = "id") val id: String,
                @property:Label(value = "name") val name: String,
                @Label(value = "plain") plain: Int,
            )

            fun top(@Label(value = "p") p: Int, @Label(value = "q") vararg rest: Int): Int = p + rest.size
            """, includeStdlib: true)
    }

    @Test
    func modifiersAfterAnnotationArgumentsAreStillChecked() throws {
        _ = try semaContext(
            from: """
                annotation class Label(val value: String)
                fun top(@Label(value = "p") private p: Int): Int = p
                """,
            expecting: [.error("KSWIFTK-SEMA-0400", containing: "modifier 'private' is not applicable to 'value parameter'")],
            includeStdlib: true
        )
    }
}
#endif
