@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct DefinitePropertyInitializationTests {
    // Keep the matrix directly reusable with the Kotlin 2.3.10 oracle.
    static let accepted = [
        "class Box { constructor() { TARGET = 1 }; KIND value: Int }",
        "class Box { KIND value: Int; constructor() { try { return } finally { TARGET = 1 } } }",
        "class Box { KIND value: Int; constructor() { outer@ while (true) { while (true) { TARGET = 1; break@outer } } } }",
        "class Box { KIND value: Int; constructor() { TARGET = 1 } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { if (flag) TARGET = 1 else TARGET = 2 } }",
        "class Box { KIND value: Int; constructor() : this(1) {}; constructor(x: Int) { TARGET = x } }",
        "class Box { KIND value: Int; constructor(x: Int) { TARGET = x }; constructor() : this(1) {} }",
        "class Box { KIND value: Int; init { TARGET = 1 }; constructor() {} }",
        "class Box { KIND value: Int; init { val x = 1 }; init { TARGET = 2 }; constructor() {} }",
        "class Box() { KIND value: Int; init { TARGET = 1 }; constructor(x: Int) : this() {} }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { if (flag) { TARGET = 1; return }; TARGET = 2 } }",
        "class Box { KIND value: Int; constructor(flag: Boolean, failure: Throwable) { if (flag) throw failure; TARGET = 2 } }",
        "class Box { KIND value: Int; constructor() { while (true) { TARGET = 1; break } } }",
        "class Box { KIND value: Int; constructor() { do { TARGET = 1 } while (false) } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { when (flag) { true -> TARGET = 1; false -> TARGET = 2 } } }",
        "class Box { KIND value: Int; constructor() { try {} finally { TARGET = 1 } } }",
        "class Box { KIND value: Int; constructor(flag: Boolean, failure: Throwable) { try { if (flag) throw failure; TARGET = 1 } catch (e: Throwable) { throw e } } }",
        "class Box { KIND value: Int; constructor(flag: Boolean, failure: Throwable) { try { if (flag) throw failure } catch (e: Throwable) {} finally { TARGET = 1 } } }",
        "abstract class Box { KIND value: Int; constructor() { TARGET = 1 } }",
        "object Box { KIND value: Int; init { TARGET = 1 } }",
        "fun make() { class Box { KIND value: Int; constructor() { TARGET = 1 } } }",
    ]

    static let rejected = [
        "class Box { KIND value: Int; init { TARGET = 1 }; constructor(failure: Throwable) { throw failure } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { outer@ while (true) { if (flag) break@outer; TARGET = 1; break@outer } } }",
        "class Box { KIND value: Int; constructor(failure: Throwable) { throw failure } }",
        "class Box { KIND value: Int; constructor(failure: Throwable) { TARGET = 1; throw failure } }",
        "class Box { KIND value: Int; constructor(failure: Throwable) { throw failure }; constructor() { TARGET = 1 } }",
        "class Box { KIND value: Int; constructor() { while (true) {} } }",
        "class Box { KIND value: Int; constructor() { try { TARGET = 1 } finally { while (true) {} } } }",
        "class Box { KIND value: Int; constructor() {} }",
        "class Box { KIND value: Int; init {} }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { if (flag) TARGET = 1 } }",
        "class Box { KIND value: Int; constructor() { TARGET = 1 }; constructor(x: Int) {} }",
        "class Box { KIND value: Int; constructor() : this(1) {}; constructor(x: Int) {} }",
        "class Box() { KIND value: Int; constructor(x: Int) : this() { TARGET = x } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { if (flag) return; TARGET = 1 } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { while (flag) { TARGET = 1; break } } }",
        "class Box { KIND value: Int; constructor() { while (false) { TARGET = 1 } } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { do { if (flag) break; TARGET = 1 } while (false) } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { when { flag -> TARGET = 1 } } }",
        "class Box { KIND value: Int; constructor(flag: Boolean, failure: Throwable) { try { if (flag) throw failure; TARGET = 1 } catch (e: Throwable) {} } }",
        "class Box { KIND value: Int; constructor(flag: Boolean) { try {} finally { if (flag) TARGET = 1 } } }",
        "class Box { KIND value: Int; constructor() { val f = { TARGET = 1 } } }",
        "abstract class Box { KIND value: Int; constructor() {} }",
        "object Box { KIND value: Int; init {} }",
        "fun make() { class Box { KIND value: Int; constructor() {} } }",
    ]

    static let variants = ["val", "var"].flatMap { kind in
        ["value", "this.value", "this@Box.value"].map { "\(kind):\($0)" }
    }

    @Test(arguments: accepted, variants)
    func acceptsEveryNormalExit(source: String, variant: String) throws {
        try check(source.replacingOccurrences(of: "KIND", with: variant.hasPrefix("val:") ? "val" : "var").replacingOccurrences(of: "TARGET", with: String(variant.split(separator: ":", maxSplits: 1)[1])), missing: 0)
    }

    @Test(arguments: rejected, variants)
    func rejectsMissingNormalExit(source: String, variant: String) throws {
        try check(source.replacingOccurrences(of: "KIND", with: variant.hasPrefix("val:") ? "val" : "var").replacingOccurrences(of: "TARGET", with: String(variant.split(separator: ":", maxSplits: 1)[1])), missing: 1)
    }

    @Test
    func laterPropertiesAreNotRequiredWhenClassInitializationCannotComplete() throws {
        try check("""
        fun TODO(): Nothing = TODO()
        class C {
            val todo: String = TODO()
            val uninitializedVal: String
            var uninitializedVar: String
        }
        class Foo {
            init { TODO() }
            val uninitializedVal: String
            var uninitializedVar: String
        }
        class Bar {
            val initializedVal = 43
            init { TODO() }
            val uninitializedVal: String
            var uninitializedVar: String
        }
        class ThrowingInit(failure: Throwable) {
            init { throw failure }
            val uninitializedVal: String
        }
        """, missing: 0)

        try check("""
        fun TODO(): Nothing = TODO()
        class SometimesCompletes(flag: Boolean) {
            init { if (flag) TODO() }
            val uninitialized: String
        }
        """, missing: 1)

        try check("""
        class NormallyCompletingInitializer {
            val initialized = 43
            val uninitialized: String
        }
        """, missing: 1)

        try check("""
        class SecondaryConstructorThatThrows {
            val uninitialized: Int
            constructor(failure: Throwable) { throw failure }
        }
        """, missing: 1)
    }

    @Test
    func fieldAnnotationsDoNotSuppressMissingInitialization() throws {
        try check("""
        @Target(AnnotationTarget.FIELD)
        annotation class FieldMark
        class EmptyConstructor {
            @FieldMark val immutable: Int
            @field:FieldMark var mutable: Int
            constructor() {}
        }
        class UnmarkedEmptyConstructor {
            val immutable: Int
            var mutable: Int
            constructor() {}
        }
        """, missing: 4, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])
    }

    @Test
    func excludesLateinitAbstractAndFieldlessProperties() throws {
        try check("""
        abstract class Box {
            abstract val abstractValue: Int
            lateinit var deferred: String
            val computed: Int get() = 1
            var computedMutable: Int
                get() = 1
                set(value) {}
            constructor() {}
        }
        """, missing: 0)
    }

    @Test
    func typeUseAnnotationPlacementDoesNotHideComputedGetterBodies() throws {
        try check("""
        @Target(AnnotationTarget.TYPE)
        annotation class TypeAnn(val name: String)

        class MixedPlacement {
            val getterAnnotated: Int
                get(): @TypeAnn("1") Int = 123
            val propertyAnnotated: @TypeAnn("1") Int
                get(): Int = 123
        }

        class GetterPlacementControl {
            val first: Int
                get(): @TypeAnn("1") Int = 123
            val second: Int
                get(): @TypeAnn("1") Int = 123
        }

        class PropertyPlacementControl {
            val first: @TypeAnn("1") Int
                get(): Int = 123
            val second: @TypeAnn("1") Int
                get(): Int = 123
        }

        class GetterPlacementAlone {
            val value: Int
                get(): @TypeAnn("1") Int = 123
        }

        class PropertyPlacementAlone {
            val value: @TypeAnn("1") Int
                get(): Int = 123
        }
        """, missing: 0, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])
        try check("class Stored { val uninitialized: Int }", missing: 1)
    }

    @Test
    func defaultAccessorAndBackingFieldStillRequireInitialization() throws {
        try check("""
        class Box {
            val immutable: Int get() = field
            var mutable: Int
                get() = 1
            constructor() {}
        }
        """, missing: 2)
    }

    @Test
    func customSetterDoesNotProveBackingFieldInitialization() throws {
        try check("class Box { var value: Int; set(v) { field = v }; constructor() { value = 1 } }", missing: 1)
    }

    @Test
    func assignmentToAnotherInstanceDoesNotInitializeThisInstance() throws {
        try check("class Box { var value: Int; constructor(other: Box) { other.value = 1 } }", missing: 1)
    }

    private func check(_ source: String, missing: Int, bundledStdlibFiles: [String] = []) throws {
        let ctx = try semaContext(
            from: source,
            expecting: missing == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-0424", count: missing, atLeast: true)],
            bundledStdlibFiles: bundledStdlibFiles
        )
        let errors = ctx.errorDiagnostics
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0424" }.count == missing, "\(source): \(errors)")
        if missing == 0 { #expect(errors.isEmpty, "\(source): \(errors)") }
    }
}

@Suite
struct MutableNullAssertionTests {
    private let declarations = """
    class Node(val value: Int, val next: Node?) {
        fun run(n: Node): Int = n.value
    }
    fun read(node: Node): Int = node.value
    fun next(node: Node): Node? = node.next
    """

    @Test(arguments: [
        """
        var node = head
        var total = 0
        do {
            node!!
            total += read(node)
            node = next(node)
        } while (node != null)
        return total
        """,
        """
        val action = {
            var node = head
            var total = 0
            do {
                node!!
                total += read(node)
                node = next(node)
            } while (node != null)
            total
        }
        return action()
        """,
        """
        var node = head
        node!!
        val result = read(node)
        node = null
        return result
        """,
        """
        val node = head
        node!!
        return read(node)
        """
    ])
    func narrowsSequencedLocalAfterAssertion(body: String) throws {
        let context = makeContext(declarations + "\nfun check(head: Node?): Int {\n" + body + "\n}")
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let calls = sema.bindings.callBindings.values.filter { binding in
            guard let function = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return context.interner.resolve(function.name) == "read"
        }
        #expect(!calls.isEmpty)
    }

    @Test(arguments: [
        "var node = head; node!!; node = null; return read(node)",
        "var node = head; val mutate = { node = null }; node!!; val result = read(node); mutate(); return result",
        "var node = head; if (flag) { node!! }; return read(node)",
        "var node = head; do { node!!; node = next(node) } while (flag); return read(node)"
    ])
    func rejectsInvalidatedOrDeferredNarrowing(body: String) throws {
        let context = makeContext(declarations + "\nfun check(head: Node?, flag: Boolean): Int {\n" + body + "\n}")
        try runSema(context)
        let errors = context.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0473" }, "\(errors)")
    }

    // KUU-3943: `x!!` inside an `&&`/`||` operand narrows on every branch where
    // it was actually evaluated. The then-body of `cond && x!!.prop` proves
    // `x` non-null because reaching it required evaluating the `!!`.
    @Test(arguments: [
        // `x!!` on the right of `&&`: narrowed inside the then-body.
        "var node = head; if (flag) { node = Node(1, null) }; if (flag && node!!.value > 0) { return read(node) }; return 0",
        // `x!!` on the right of `||`: narrowed inside the else-body.
        "var node = head; if (flag) { node = Node(1, null) }; if (flag || node!!.value > 0) { return 0 } else { return read(node) }",
        // `x!!` on the left of `&&` always runs: narrowed in both bodies.
        "var node = head; if (flag) { node = Node(1, null) }; if (node!!.value > 0 && flag) { return read(node) } else { return read(node) }",
        // `x!!` as a call argument on the right of `&&`, directly and nested in a string template.
        #"var other = head; if (flag) { other = Node(1, null) }; if (flag && "${read(other!!)}" != "") { read(other) }; var node = head; if (flag) { node = Node(1, null) }; if (flag && read(node!!) > 0) { return read(node) }; return 0"#,
        // `x!!` on the left of `||` always runs: narrowed after the if too.
        "var node = head; if (flag) { node = Node(1, null) }; if (node!!.value > 0 || flag) { }; return read(node)",
        // `&&` RHS `!!` narrows the while-body the same way.
        "var node = head; if (flag) { node = Node(1, null) }; var i = 0; while (flag && node!!.value > 0 && i < 1) { i += read(node) }; return i",
        // Subjectless when conditions take the same branchOnCondition path.
        "var node = head; if (flag) { node = Node(1, null) }; return when { flag && node!!.value > 0 -> read(node); else -> 0 }"
    ])
    func narrowsEvaluatedNullAssertThroughCompositeCondition(body: String) throws {
        let context = makeContext(declarations + "\nfun check(head: Node?, flag: Boolean): Int {\n" + body + "\n}")
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // `&&` else-body: the `x!!` did not run on the `flag == false` path.
        "var node = head; if (flag) { node = Node(1, null) }; if (flag && node!!.value > 0) { } else { return read(node) }; return 0",
        // `||` then-body: merges paths that did and did not evaluate `x!!`.
        "var node = head; if (flag) { node = Node(1, null) }; if (flag || node!!.value > 0) { return read(node) }; return 0",
        // A stored `&&` result leaves a path where `x!!` never ran.
        "var node = head; if (flag) { node = Node(1, null) }; val b = flag && node!!.value > 0; return read(node)",
        // `x!!` inside a safe-call argument evaluates only on the non-null path.
        "var node = head; var box: Node? = Node(1, null); if (flag) { node = Node(1, null) }; if (box?.run(node!!) == 1) { } else { return read(node) }; return 0"
    ])
    func rejectsNullAssertNarrowingOnUnevaluatedPaths(body: String) throws {
        let context = makeContext(declarations + "\nfun check(head: Node?, flag: Boolean): Int {\n" + body + "\n}")
        try runSema(context)
        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.contains {
            $0.code == "KSWIFTK-SEMA-0473" && $0.message.contains("Argument type mismatch")
        }, "\(errors)")
    }

    // KUU-3966: `x!!`/`x as T` in the receiver position of a member call
    // nested inside `?.` arguments stays on the conditional path. A call's
    // receiver is evaluated iff the member call itself is — it inherits the
    // outer `?.` conditionality rather than becoming unconditional.
    private let boxDeclarations = """
    class Idx(val v: Int = 0) { operator fun get(i: Int): Int = i }
    class Box(var v: Int = 0) {
        fun run(n: Int): Int = n + v
        fun runOpt(n: Int?): Int = n ?: v
        fun makeFn(): (Int) -> Int = { it }
    }
    """

    @Test(arguments: [
        // Ticket MRE: `y!!` is the receiver of `.v` inside `x?.` arguments.
        "var y: Box? = null; var x: Box? = Box(); if (flag) { y = Box() }; x?.run(y!!.v); return y.v",
        // A member call with its own arguments in the same receiver position.
        "var y: Box? = null; var x: Box? = Box(); if (flag) { y = Box() }; x?.run(y!!.run(1)); return y.v",
        // `x as T` narrows a stable (val) local through the same leak.
        "val y: Box? = if (flag) Box() else null; var x: Box? = Box(); x?.run((y as Box).v); return y.v",
        // A nested member-call receiver in the argument keeps `x!!` conditional.
        "var x: Box? = Box(); var z: Box? = null; if (flag) { z = Box() }; z?.runOpt((x!!).v); return x.v",
        // Indexed-access receiver in the same position.
        "var x: Idx? = Idx(); var z: Box? = null; if (flag) { z = Box() }; z?.runOpt((x!!)[0]); return x.v",
    ])
    func rejectsReceiverPositionNarrowingLeakThroughSafeCallArgs(body: String) throws {
        let context = makeContext(boxDeclarations + "\nfun check(flag: Boolean): Int {\n" + body + "\n}")
        try runSema(context)
        let errors = context.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0026" }, "\(errors)")
    }

    // The receiver of `a?.b` / `a?.b = v` / `(a?.f)()` is evaluated iff the
    // call itself is, so an `x!!` there narrows when the enclosing call is
    // unconditional.
    @Test(arguments: [
        // The `?.` receiver itself runs before the null check.
        "var x: Box? = Box(); (x!!)?.run(1); return x.v",
        // Safe member-assign receiver.
        "var x: Box? = Box(); (x!!)?.v = 3; return x.v",
        // `.call` callee spine keeps the `?.` receiver unconditional.
        "var x: Box? = Box(); (x!!)?.makeFn()(1); return x.v",
        // A plain `.` call narrows its receiver-position `!!` unconditionally.
        "var x: Box? = Box(); var y: Box? = null; if (flag) { y = Box() }; if (x != null) { x.run(y!!.v); return y.v }; return 0",
    ])
    func narrowsNullAssertOnEvaluatedCallSpine(body: String) throws {
        let context = makeContext(boxDeclarations + "\nfun check(flag: Boolean): Int {\n" + body + "\n}")
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    private func makeContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return context
    }
}

@Suite
struct MutableLocalAssignmentFlowRefinementTests {
    private func context(_ source: String) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        _ = try #require(CompilerOptions.defaultStdlibLibraryPath, "Expected a fresh shared stdlib artifact")
        return makeContextFromSource(source, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func refinesComparableLocalFromArrayElementInsideBranch() throws {
        let ctx = try context("""
        fun <T : Comparable<T>> swapIfNeeded(array: Array<T>) {
            var temp: Comparable<T>
            if (array[0] > array[1]) {
                temp = array[0]
                array[0] = array[1]
                array[1] = temp
            }
        }

        fun <T : Comparable<T>> firstValAssignment(array: Array<T>) {
            val temp: Comparable<T>
            temp = array[0]
            array[1] = temp
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func acceptsTypeParameterLocalControl() throws {
        let ctx = try context("""
        fun <T : Comparable<T>> swapIfNeeded(array: Array<T>) {
            var temp: T
            if (array[0] > array[1]) {
                temp = array[0]
                array[0] = array[1]
                array[1] = temp
            }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func rejectsExplicitComparableValueAsArrayElement() throws {
        let ctx = try context("""
        fun <T : Comparable<T>> reject(array: Array<T>, comparable: Comparable<T>) {
            array[0] = comparable
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
    }

    @Test func doesNotLeakBranchAssignmentRefinementPastMerge() throws {
        let ctx = try context("""
        fun <T : Comparable<T>> rejectAfterMerge(array: Array<T>, flag: Boolean) {
            var temp: Comparable<T> = array[0]
            if (flag) temp = array[1]
            array[0] = temp
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
    }

    @Test func broadReassignmentClearsBranchLocalRefinement() throws {
        let ctx = try context("""
        fun <T : Comparable<T>> rejectAfterReassignment(
            array: Array<T>, comparable: Comparable<T>, flag: Boolean
        ) {
            var temp: Comparable<T> = array[0]
            if (flag) {
                temp = array[0]
                temp = comparable
                array[0] = temp
            }
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
    }
}

@Suite
struct MutableStateFlowPropertyTests {
    @Test(arguments: [false, true])
    func valueAssignmentLowersWithSourceAndArtifactStdlib(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = try loweringContext(
            from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.flow.*

        fun update(state: MutableStateFlow<Int>) {
            state.value = 5
            state.value += 2
        }

        fun <T> replace(state: MutableStateFlow<T>, next: T) {
            state.value = next
        }

        fun main() = runBlocking {
            val state = MutableStateFlow(0)
            update(state)
            val view: StateFlow<Int> = state
            println(view.value)
            val nullable = MutableStateFlow<String?>("initial")
            replace(nullable, null)
            println(nullable.value)
        }
        """,
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let flowPackage = ["kotlinx", "coroutines", "flow"].map(ctx.interner.intern)
        let mutableValue = try #require(sema.symbols.lookup(
            fqName: flowPackage + [ctx.interner.intern("MutableStateFlow"), ctx.interner.intern("value")]
        ))
        #expect(sema.symbols.symbol(mutableValue)?.flags.contains(.mutable) == true)
        #expect(sema.symbols.isSourceBackedSymbol(mutableValue))
        let readOnlyValue = try #require(sema.symbols.lookup(
            fqName: flowPackage + [ctx.interner.intern("StateFlow"), ctx.interner.intern("value")]
        ))
        #expect(sema.symbols.symbol(readOnlyValue)?.flags.contains(.mutable) == false)
    }
}
