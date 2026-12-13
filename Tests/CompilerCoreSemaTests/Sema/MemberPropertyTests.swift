@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct MemberPropertyAssignmentTests {
    private static let declarations = """
    import kotlin.reflect.KClass
    class Box<T>(var value: T)
    class Maybe<T>(var value: T?)
    open class Parent<T>(var inherited: T)
    class Child<T>(value: T) : Parent<T>(value)
    abstract class ReadOnlyParent { abstract val x: String }
    interface MutableSibling { var x: String }
    abstract class JoinedProperty : ReadOnlyParent(), MutableSibling
    class JoinedPropertyImpl(override var x: String) : JoinedProperty()
    open class ProtectedSetterParent {
        open var restricted: String = ""
            protected set
    }
    interface ReadOnlySibling { val restricted: String }
    abstract class ProtectedSetterJoin : ProtectedSetterParent(), ReadOnlySibling
    class Plain {
        var value: Int = 0
        var longValue: Long = 0
        var byteValue: Byte = 0
        val fixed: Int = 0
        private var hidden: Int = 0
        var custom: Int = 0
            set(v) { field = v * 2 }
        var restricted: Int = 0
            private set
        fun update() { this.hidden = 1; this.restricted = 2; this.value = 3 }
    }
    class Container<T>(var nested: Box<T>, var callback: (T) -> Int)
    class ClassHolder<T : Any>(var klass: KClass<T>)
    class CallbackHolder<T>(var callback: (Box<T>) -> Int)
    class NullableCallbackHolder<T>(var callback: (Box<T?>) -> Int)
    class Dep<A, B : A>(var callback: (B) -> Int)
    """

    struct AssignmentCase: Sendable {
        let source: String
        let diagnostic: String?
    }

    static let cases: [AssignmentCase] = [
        .init(source: "fun wrong() { val box = Box(1); box.value = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test() { val box = Box(1); box.value = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Plain) { box.value = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Plain) { box.value = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Box<Int>) { box.value = null }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<Int?>) { box.value = null }", diagnostic: nil),
        .init(source: "fun test(box: Child<Int>) { box.inherited = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Child<Int>) { box.inherited = 2 }", diagnostic: nil),
        .init(source: "fun <T> test(box: Box<T>, value: T) { box.value = value }", diagnostic: nil),
        .init(source: "fun <T> test(box: Box<T>) { box.value = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<in Int>) { box.value = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Box<in Int>) { box.value = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<out Int>) { box.value = 2 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<*>) { box.value = 2 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<*>) { box.value = null }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<out Int?>) { box.value = null }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Maybe<out Int>) { box.value = null }", diagnostic: nil),
        .init(source: "fun test(box: Maybe<*>) { box.value = null }", diagnostic: nil),
        .init(source: "fun test(box: Maybe<out Int>) { box.value = 2 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Child<out Int>) { box.inherited = 2 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Child<in Int>) { box.inherited = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Plain) { box.fixed = 2 }", diagnostic: "KSWIFTK-SEMA-0014"),
        .init(source: "fun test(box: JoinedProperty) { box.x = \"OK\" }", diagnostic: nil),
        .init(source: "fun test(box: JoinedProperty) { box.x = 1 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: ReadOnlyParent) { box.x = \"no\" }", diagnostic: "KSWIFTK-SEMA-0014"),
        .init(source: "fun test(box: ProtectedSetterJoin) { box.restricted = \"no\" }", diagnostic: "KSWIFTK-SEMA-0041"),
        .init(source: "fun test(box: Plain) { box.hidden = 2 }", diagnostic: "KSWIFTK-SEMA-0040"),
        .init(source: "fun test(box: Plain) { box.restricted = 2 }", diagnostic: "KSWIFTK-SEMA-0040"),
        .init(source: "fun test(box: Plain) { box.missing = 2 }", diagnostic: "KSWIFTK-SEMA-0022"),
        .init(source: "fun test(box: Plain) { box.custom = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Plain) { box.custom = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Plain) { box.longValue = 2; box.byteValue = 127 }", diagnostic: nil),
        .init(source: "fun test(box: Plain) { box.byteValue = 128 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Plain, value: Int) { box.longValue = value }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Box<Long>) { box.value = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Plain?) { box.value = 2 }", diagnostic: "KSWIFTK-SEMA-0026"),
        .init(source: "fun test(box: Plain?) { if (box != null) box.value = 2 }", diagnostic: nil),
        .init(source: "fun test(box: Container<out Int>, value: Box<Nothing>) { box.nested = value }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Container<in Int>, value: Box<Int>) { box.nested = value }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: Container<out Int>) { box.callback = { it + 1 } }", diagnostic: nil),
        .init(source: "fun test(box: Box<(Int) -> Int>) { box.value = { it + 1 } }", diagnostic: nil),
        .init(source: "fun test(box: Box<(Int) -> Int>) { box.value = { \"wrong\" } }", diagnostic: "KSWIFTK-SEMA-0469"),
        .init(source: "fun test(box: ClassHolder<Int>) { box.klass = Int::class }", diagnostic: nil),
        .init(source: "fun test(box: ClassHolder<Int>) { box.klass = String::class }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: ClassHolder<in Int>) { box.klass = Int::class }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: ClassHolder<out Int>) { box.klass = Int::class }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun <B : Box<Int>> test(box: B) { box.value = 1 }", diagnostic: nil),
        .init(source: "fun <B : Box<Int>> test(box: B) { box.value = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun <B : Box<out Int>> test(box: B) { box.value = 1 }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: CallbackHolder<out Int>, fn: (Box<out Int>) -> Int) { box.callback = fn }", diagnostic: nil),
        .init(source: "fun test(box: CallbackHolder<out Int>, fn: (Box<Int>) -> Int) { box.callback = fn }", diagnostic: "KSWIFTK-SEMA-0470"),
        .init(source: "fun test(box: CallbackHolder<in Int>, fn: (Box<in Int>) -> Int) { box.callback = fn }", diagnostic: nil),
        .init(source: "fun test(box: NullableCallbackHolder<out Int>, fn: (Box<out Int?>) -> Int) { box.callback = fn }", diagnostic: nil),
        .init(source: "fun test(box: Dep<Int, *>, fn: (Int) -> Int) { box.callback = fn }", diagnostic: nil),
        .init(source: "fun test(box: Dep<Int, in Nothing>, fn: (Int) -> Int) { box.callback = fn }", diagnostic: nil),
        .init(source: "fun test() { val box = object { var value: Int = 0 }; box.value = 1 }", diagnostic: nil),
        .init(source: "fun test() { val box = object { var value: Int = 0 }; box.value = \"wrong\" }", diagnostic: "KSWIFTK-SEMA-0470"),
    ]

    private func context(_ source: String, libraries: [String] = []) -> CompilationContext {
        let path = "/virtual/member-assignment.kt"
        let ctx = makeCompilationContext(inputs: [path], searchPaths: libraries, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: cases)
    func sourceAssignments(example: AssignmentCase) throws {
        let ctx = context(Self.declarations + "\n" + example.source)
        try runSema(ctx)
        assertResult(example, ctx: ctx)
    }

    @Test(arguments: ["v1", "v2", "v3"], [false, true])
    func freshLibraryAssignments(format: String, includeNonPublic: Bool) throws {
        try withFreshLibrary(Self.declarations, format: format, includeNonPublic: includeNonPublic) { library in
            for example in Self.cases {
                let consumer = context(example.source, libraries: [library])
                try runSema(consumer)
                // Private declarations omitted from public metadata must still
                // fail during Sema, rather than becoming an unresolved KIR call.
                let expected = !includeNonPublic && example.source.contains("box.hidden")
                    ? AssignmentCase(source: example.source, diagnostic: "KSWIFTK-SEMA-0022") : example
                assertResult(expected, ctx: consumer)
            }
        }
    }

    private func withFreshLibrary(
        _ source: String, format: String, includeNonPublic: Bool = false,
        body: (String) throws -> Void
    ) throws {
        let producer = context(source)
        try runSema(producer)
        #expect(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "AssignmentProducer",
            interner: producer.interner, functionLinkNames: [:], includeNonPublic: includeNonPublic
        )
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try "{\"formatVersion\":\(format == "v3" ? 2 : 1),\"moduleName\":\"AssignmentProducer\",\"metadata\":\"metadata.bin\"}"
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let data: Data
        switch format {
        case "v1": data = Data(encoder.serialize(records).utf8)
        case "v2": data = Data(encoder.serializeIndexed(records).utf8)
        default: data = encoder.serializeCompactIndexed(records)
        }
        try data.write(to: directory.appendingPathComponent("metadata.bin"))
        try body(directory.path)
    }

    @Test(arguments: ["v1", "v2", "v3"])
    func independentLibrariesKeepTheirOwnUpperBounds(format: String) throws {
        try withFreshLibrary("interface First<T : Int> { var callback: (T) -> Int }", format: format) { first in
            try withFreshLibrary("interface Second<T : String> { var callback: (T) -> Int }", format: format) { second in
                let valid = context("""
                fun test(first: First<*>, second: Second<*>, fi: (Int) -> Int, fs: (String) -> Int) {
                    second.callback = fs
                    first.callback = fi
                }
                """, libraries: [first, second])
                try runSema(valid)
                #expect(!valid.diagnostics.hasError, "\(valid.diagnostics.diagnostics)")
                let invalid = context("""
                fun test(first: First<*>, second: Second<*>, fs: (String) -> Int) {
                    second.callback = fs
                    first.callback = fs
                }
                """, libraries: [first, second])
                try runSema(invalid)
                assertHasDiagnostic("KSWIFTK-SEMA-0470", in: invalid)
            }
        }
    }

    private func assertResult(_ example: AssignmentCase, ctx: CompilationContext) {
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        if let code = example.diagnostic {
            #expect(errors.contains { $0.code == code }, "\(example.source): \(errors)")
            #expect(errors.allSatisfy { $0.code == code }, "Unexpected diagnostics for \(example.source): \(errors)")
        } else {
            #expect(errors.isEmpty, "\(example.source): \(errors)")
        }
    }

    @Test(arguments: [
        "class Init { val value: Long; init { this.value = 2 } }",
        "class Init { val value: Long; constructor() { this.value = 2 } }"
    ])
    func ownValInitialization(source: String) throws {
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func initializerCannotAssignAnotherInstancesVal() throws {
        let ctx = context("class Init(other: Init) { val value: Int = 0; init { other.value = 2 } }")
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0014", in: ctx)
    }

    @Test
    func incompatibleInheritedMutablePropertiesCannotBeWritten() throws {
        let ctx = context("""
        interface StringValue { var value: String }
        interface IntValue { var value: Int }
        abstract class AmbiguousValue : StringValue, IntValue
        fun write(value: AmbiguousValue) { value.value = "x" }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "Incompatible inherited setters must not be accepted.")
    }

    @Test
    func contextualLiteralsBindToPropertyTypes() throws {
        let ctx = context(Self.declarations + "\nfun test(box: Plain) { box.longValue = 2; box.byteValue = -128 }")
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, type) in [("longValue", sema.types.longType), ("byteValue", sema.types.byteType)] {
            let assignment = try #require(firstExprID(in: ast) { _, expr in
                guard case let .memberAssign(_, callee, _, _) = expr else { return false }
                return ctx.interner.resolve(callee) == name
            })
            guard case let .memberAssign(_, _, value, _) = ast.arena.expr(assignment) else { continue }
            #expect(sema.bindings.exprType(for: value) == type)
        }
    }
}

/// KUU-3904: reading a member property whose backing field is not yet
/// initialized reports `KSWIFTK-SEMA-0031` ("Variable must be initialized
/// before use") instead of silently observing a zeroed or null field at
/// runtime — kotlinc rejects the same programs with
/// `variable 'x' must be initialized`.
@Suite
struct MemberPropertyReadBeforeInitializationTests {
    static let rejected = [
        // Property initializer reading a property declared later.
        "class Box { val x = TARGET; val value = 1 }",
        "class Box { val x = TARGET; var value = 1 }",
        "class Box { val x = this.TARGET; val value = 1 }",
        "class Box { val x = this@Box.TARGET; val value = 1 }",
        // Invoking a function-typed property declared later.
        "class Box { val x = TARGET(); val value: () -> Int = { 3 } }",
        "class Box { val x = this.TARGET(); val value: () -> Int = { 3 } }",
        // A custom accessor that touches `field` still reads real storage.
        "class Box { val x = TARGET; val value: Int get() = field }",
        // Read before a definite assignment inside an init block.
        "class Box { var value: Int; init { val z = TARGET; value = 1 } }",
        // Init block running before the property's own initializer.
        "class Box { init { val z = TARGET }; var value = 1 }",
        // Secondary constructor bodies follow the same definite-init flow.
        "class Box { var value: Int; constructor() { val z = TARGET; value = 1 } }",
        // A compound assignment reads the field before writing it back.
        "class Box { var value: Int; init { TARGET += 1 } }",
        "class Box { var value: Int; init { this.TARGET += 1 } }",
        // Virtual dispatch still reads this class's unwritten backing field.
        "open class Box { val x = TARGET; open val value = 1 }",
        "open class Base { open val value = 1 }; class Box : Base() { val x = TARGET; override val value = 2 }",
        // A property's own initializer reading itself.
        "class Box { val value: Int = TARGET }",
        // Objects and local classes follow the same initialization order.
        "object Box { val x = TARGET; val value = 1 }",
        "fun make() { class Box { val x = TARGET; val value = 1 } }",
    ]

    static let accepted = [
        // Reading a property whose initializer already ran.
        "class Box { val value = 1; val x = TARGET + 1 }",
        // Primary-constructor properties are initialized before the body.
        "class Box(val value: Int) { val x = TARGET }",
        // Member functions may be forward-referenced, even when their body
        // reads a later-declared property (kotlinc does not analyze calls).
        "class Box { val x = pick(); val value = 1; fun pick() = 2 }",
        "class Box { val x = pick(); val value = 1; fun pick() = TARGET }",
        // Lambdas run after construction completes, even as inline arguments.
        "class Box { val cb = { TARGET }; val value = 1 }",
        """
        inline fun <T> runIt(block: () -> T): T = block()
        class Box { var value: Int; init { runIt { val z = TARGET }; value = 1 } }
        """,
        // Accessor-only properties have no backing field to read.
        "class Box { val x = TARGET; val value: Int get() = 3 }",
        // `lateinit` deliberately defers initialization to a runtime check.
        "class Box { val x = TARGET; lateinit var value: String }",
        // `const val` reads are compile-time constants.
        "object Box { val x = TARGET; const val value = 1 }",
        // Properties of other instances are not this instance's init state.
        "class Box { val x = other.TARGET; lateinit var other: Box; val value = 1 }",
        // Inherited fields are initialized by the super constructor first.
        "open class Base { val value = 1 }; class Box : Base() { val x = TARGET }",
        // Write-then-read inside the same init block.
        "class Box { var value: Int; init { TARGET = 1; val z = TARGET } }",
        "class Box { var value = 1; init { TARGET += 1 } }",
        // `plusAssign` mutates an initialized `val` in place; it is no reassignment.
        "class Acc { operator fun plusAssign(x: Int) {} }; class Box { val value = Acc(); init { TARGET += 1 } }",
        "class Acc { operator fun plusAssign(x: Int) {} }; class Box { val value = Acc(); init { this.TARGET += 1 } }",
        // Companion members belong to a different receiver.
        "class Box { val x = TARGET; companion object { val value = 1 } }",
        "class Acc { operator fun plusAssign(x: Int) {} }; object Box { val value = Acc(); init { TARGET += 1 } }",
        "class Acc { operator fun plusAssign(x: Int) {} }; class Box { companion object { val value = Acc(); init { TARGET += 1 } } }",
    ]

    @Test(arguments: rejected)
    func rejectsUninitializedRead(source: String) throws {
        try check(
            source.replacingOccurrences(of: "TARGET", with: "value"),
            expectedReadErrors: 1
        )
    }

    @Test(arguments: accepted)
    func acceptsInitializedOrDeferredRead(source: String) throws {
        try check(
            source.replacingOccurrences(of: "TARGET", with: "value"),
            expectedReadErrors: 0
        )
    }

    // Without a `plusAssign` operator, `+=` on an initialized `val` is still
    // a reassignment.
    @Test
    func valCompoundAssignWithoutAssignOperatorStillReportsReassignment() throws {
        let ctx = try semaContext(from: "class Box { val value = 1; init { value += 1 } }", expecting: [.anySeverity("KSWIFTK-SEMA-0014", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0014" })
    }

    private func check(_ source: String, expectedReadErrors: Int) throws {
        let ctx = try semaContext(from: source, expecting: expectedReadErrors == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-0031", count: expectedReadErrors, atLeast: true)], includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.filter { $0.code == "KSWIFTK-SEMA-0031" }.count == expectedReadErrors,
            "\(source): \(errors)"
        )
        if expectedReadErrors == 0 { #expect(errors.isEmpty, "\(source): \(errors)") }
    }
}

@Suite(.serialized)
struct MemberPropertyUsageAnnotationTests {
    @Test(arguments: [false, true], [false, true])
    func implicitMutationsCheckPropertyAnnotations(optedIn: Bool, member: Bool) throws {
        let prefix = optedIn ? "@file:OptIn(ExperimentalProperty::class)\n@file:Suppress(\"DEPRECATION_ERROR\")\n" : ""
        let properties = """
        @ExperimentalProperty var count: Int = 0
        @Deprecated("use count", level = DeprecationLevel.ERROR) var old: Int = 0
        """
        let usage = """
        fun use() {
            count = 1; count += 1; ++count; count--
            val before = count++; val after = --count
            old = 1; old += 1; ++old; old--
            val oldBefore = old++; val oldAfter = --old
        }
        """
        let source = prefix + """
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        @Target(AnnotationTarget.PROPERTY)
        annotation class ExperimentalProperty
        """ + (member ? "\nopen class Api {\n\(properties)\n}\nclass Derived : Api() {\n\(usage)\n}" : "\n\(properties)\n\(usage)")
        TestStdlibCache.shared.prepare()
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, allowDefaultStdlibLibrary: true)
            try runSema(context)
            let diagnostics = context.diagnostics.diagnostics
            let optIn = diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
            let deprecated = diagnostics.filter { $0.code == "KSWIFTK-SEMA-DEPRECATED" }
            #expect(optIn.count == (optedIn ? 0 : 6), "\(diagnostics)")
            #expect(deprecated.count == (optedIn ? 0 : 6), "\(diagnostics)")
            #expect(diagnostics.count == optIn.count + deprecated.count, "\(diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func explicitReadsAndWritesCheckPropertyAnnotations(optedIn: Bool) throws {
        let prefix = optedIn ? "@file:OptIn(ExperimentalProperty::class)\n@file:Suppress(\"DEPRECATION_ERROR\")\n" : ""
        let source = prefix + """
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        @Target(AnnotationTarget.PROPERTY)
        annotation class ExperimentalProperty
        open class Api {
            @ExperimentalProperty var count: Int = 0
            @Deprecated("use count", level = DeprecationLevel.ERROR) var old: Int = 0
        }
        class Derived : Api()
        fun use(api: Derived, nullable: Api?) {
            println(api.count)
            api.count = 1
            api.count += 1
            println(nullable?.count)
            ++api.count
            api.count--
            val countBefore = api.count++
            val countAfter = --api.count
            println(api.old)
            api.old = 2
            api.old += 1
            ++api.old
            api.old--
            val oldBefore = api.old++
            val oldAfter = --api.old
        }
        """
        TestStdlibCache.shared.prepare()
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, allowDefaultStdlibLibrary: true)
            try runSema(context)
            let diagnostics = context.diagnostics.diagnostics
            let optIn = diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
            #expect(optIn.count == (optedIn ? 0 : 8), "\(diagnostics)")
            #expect(optIn.allSatisfy { $0.severity == .warning })
            let deprecated = diagnostics.filter { $0.code == "KSWIFTK-SEMA-DEPRECATED" }
            #expect(deprecated.count == (optedIn ? 0 : 7), "\(diagnostics)")
            #expect(deprecated.allSatisfy { $0.severity == .error && $0.message.contains("use count") })
            #expect(diagnostics.count == optIn.count + deprecated.count, "\(diagnostics)")
        }
    }
}

@Suite
struct MemberValReassignmentTests {
    @Test
    func readonlyCompanionAndInstancePropertiesRejectAssignment() throws {
        let source = """
        class Number {
            val value: Int = 0
            companion object { val ZERO: Number = Number() }
        }
        fun probe(number: Number) {
            Number.ZERO = Number()
            Number.Companion.ZERO = Number()
            number.value = 1
        }
        class Consumer() {
            init { Number.ZERO = Number() }
            constructor(number: Number): this() { Number.Companion.ZERO = number }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            do {
                try runSema(ctx)
            } catch {
                // Require reassignment diagnostics rather than any pipeline failure.
            }
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 5, "\(errors)")
            #expect(errors.allSatisfy {
                $0.code == "KSWIFTK-SEMA-0014" && $0.message == "Val cannot be reassigned."
            })
        }
    }

    @Test
    func mutableWritesAndValInitializationRemainAllowed() throws {
        let source = """
        class Number {
            val value: Int
            var mutable: Int = 0
            init { this.value = 7; this.mutable = 8 }
            companion object { var current: Number = Number() }
        }
        fun probe(number: Number) {
            Number.current = Number()
            Number.Companion.current = Number()
            number.mutable = 1
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
