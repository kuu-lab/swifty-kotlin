@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ValueNameScopeResolutionTests {
    @Test
    func classifiersWithoutValuesDoNotHideOuterValues() throws {
        let source = """
        interface Marker
        object Pick : Marker
        open class Parent { interface Pick }
        class Child : Parent() {
            val picked: Marker = Pick
            fun local(): String { val Pick = "local"; return Pick }
            fun qualified(value: Parent.Pick?): Parent.Pick? = value
        }

        object HasCompanion : Marker
        open class ParentTwo { class HasCompanion { companion object : Marker } }
        class ChildTwo : ParentTwo() { val picked: Marker = HasCompanion }

        object InnerObject : Marker
        open class ParentThree { object InnerObject : Marker }
        class ChildThree : ParentThree() { val picked: Marker = InnerObject }

        object Actual : Marker
        typealias Alias = Actual
        open class ParentFour { interface Alias }
        class ChildFour : ParentFour() { val picked: Marker = Alias }

        object T
        fun <T> typeParameterDoesNotHideValue(): Any = T

        object FunctionName
        class FunctionOwner {
            fun FunctionName(): Int = 1
            fun value(): Any = FunctionName
        }
        """
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let symbolPaths = [
            ["Pick"], ["ParentTwo", "HasCompanion"],
            ["ParentThree", "InnerObject"], ["Actual"], ["T"], ["FunctionName"],
        ]
        let expected = try symbolPaths.map { path in
            try #require(sema.symbols.lookup(fqName: path.map(context.interner.intern)))
        }
        let referencedSymbols = Set(ast.arena.exprs.indices.compactMap { index in
            sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(index)))
        })
        for symbol in expected {
            #expect(referencedSymbols.contains(symbol))
        }
    }

    @Test
    func unrelatedObjectIsStillRejectedForTypedProperty() throws {
        let source = """
        interface Marker
        object Wrong
        open class Parent { interface Wrong }
        class Child : Parent() { val picked: Marker = Wrong }
        """
        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)], includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0468" })
    }

    @Test
    func qualifierStillSelectsTheNestedClassifier() throws {
        let source = """
        object Pick { val answer = 7 }
        open class Parent { interface Pick }
        class Child : Parent() { fun answer() = Pick.answer }
        """
        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    /// KUU-4192: Kotlin ranks an explicit single-name import above
    /// same-package declarations for values too, not only classifiers
    /// (KUU-1423). kotlinx-coroutines hits this with
    /// `import Channel.Factory.BUFFERED` (an `Int` const) losing to the
    /// same-package `internal val BUFFERED = Symbol(...)` in
    /// BufferedChannel.kt, which made `BUFFERED ->` when-branches report
    /// KSWIFTK-SEMA-0466.
    @Test(arguments: [false, true])
    func explicitImportValueShadowsSamePackageValue(separateFile: Bool) throws {
        let declarations = """
        internal class CellSymbol(val name: String)

        internal val BUFFERED = CellSymbol("BUFFERED")

        object ChannelFactory {
            const val BUFFERED: Int = -2
        }
        """
        let uses = """
        fun pick(capacity: Int): Int = when (capacity) {
            BUFFERED -> 1
            else -> 0
        }
        fun direct(): Int {
            val x: Int = BUFFERED
            return x
        }
        """
        let sources = separateFile
            ? ["package demo\n" + declarations,
               "package demo\nimport demo.ChannelFactory.BUFFERED\n" + uses]
            : ["package demo\nimport demo.ChannelFactory.BUFFERED\n" + declarations + "\n" + uses]

        try withTemporaryFiles(contents: sources) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let importedConst = try #require(sema.symbols.lookup(
                fqName: ["demo", "ChannelFactory", "BUFFERED"].map { context.interner.intern($0) }
            ))
            let packageValue = try #require(sema.symbols.lookup(
                fqName: ["demo", "BUFFERED"].map { context.interner.intern($0) }
            ))
            let ast = try #require(context.ast)
            let referencedSymbols = Set(ast.arena.exprs.indices.compactMap { index in
                sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(index)))
            })
            #expect(referencedSymbols.contains(importedConst))
            #expect(!referencedSymbols.contains(packageValue))
        }
    }
}

@Suite
struct ValueClassIdentityEqualityTests {
    @Test(arguments: ["===", "!=="])
    func rejectsValueClassOperands(op: String) throws {
        let source = """
        @JvmInline value class Meters(val v: Int)
        @JvmInline value class Seconds(val v: Int)
        typealias Distance = Meters
        fun constructors() = Meters(5) \(op) Meters(5)
        fun same(a: Meters, b: Meters) = a \(op) b
        fun different(a: Meters, b: Seconds) = a \(op) b
        fun nullable(a: Meters?, b: Meters?) = a \(op) b
        fun mixed(a: Meters, b: Meters?) = a \(op) b
        fun anyRight(a: Meters, b: Any) = a \(op) b
        fun anyLeft(a: Any, b: Meters) = a \(op) b
        fun nullableAny(a: Meters?, b: Any?) = a \(op) b
        fun alias(a: Distance, b: Distance) = a \(op) b
        fun cast(a: Any, b: Meters) = (a as Meters) \(op) b
        fun inferred(a: Meters): Boolean {
            val local = a
            return local \(op) a
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0472", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 11, "Expected one error per prohibited comparison: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0472" })
        #expect(errors.allSatisfy { $0.message.hasPrefix("Identity equality for arguments of types '") })
        #expect(errors.contains { $0.message == "Identity equality for arguments of types 'Meters?' and 'Meters?' is prohibited." })
        #expect(errors.contains { $0.message == "Identity equality for arguments of types 'Any' and 'Meters' is prohibited." })
    }

    @Test(arguments: ["===", "!=="])
    func preservesNullAndErasedComparisons(op: String) throws {
        let source = """
        @JvmInline value class Meters(val v: Int)
        class Reference
        fun nullRight(a: Meters?) = a \(op) null
        fun nullLeft(a: Meters?) = null \(op) a
        fun nonNullNull(a: Meters) = a \(op) null
        fun nullableNothing(a: Meters, b: Nothing?) = a \(op) b
        fun references(a: Reference, b: Reference) = a \(op) b
        fun nullableReferences(a: Reference?, b: Reference?) = a \(op) b
        fun <T> generic(a: T, b: T) = a \(op) b
        fun <T : Meters> bounded(a: T, b: T) = a \(op) b
        fun widened(a: Meters, b: Meters): Boolean {
            val x: Any = a
            val y: Any = b
            return x \(op) y
        }
        fun casts(a: Meters, b: Meters) = (a as Any) \(op) (b as Any)
        fun narrowed(a: Any, b: Any): Boolean {
            if (a is Meters && b is Meters) return a \(op) b
            return false
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Null, erased, generic and reference comparisons should remain accepted: \(errors)")
    }

    @Test func preservesStructuralEquality() throws {
        let source = """
        @JvmInline value class Meters(val v: Int)
        fun equal(a: Meters, b: Meters) = a == b
        fun notEqual(a: Meters, b: Meters) = a != b
        fun nullable(a: Meters?, b: Meters?) = a == b
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Value-class structural equality should remain accepted: \(errors)")
    }
}

@Suite
struct ValueKeywordExpressionBodyTests {
    @Test
    func bareValueInExpressionBodyPreservesNextFunctionBody() throws {
        let ctx = try semaContext(from: KotlinSourceFixtures.valueKeywordExpressionBody, includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
    }

    @Test
    func bareValueAfterAssignmentNewlinePreservesNextFunctionBody() throws {
        let ctx = try semaContext(from: KotlinSourceFixtures.valueKeywordExpressionBodyAfterAssignmentNewline, includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
    }
}

@Suite
struct ValPropertyInitializationTests {
    // Keep these source strings directly usable by the Kotlin 2.3.10 oracle.
    static let accepted = [
        "class Box { val value: Int; init { TARGET = 1 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1 else TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) { TARGET = 1 } else { TARGET = 2 } } }",
        "class Box(flag: Boolean) { val value: Int; init { when (flag) { true -> TARGET = 1; false -> TARGET = 2 } } }",
        "class Box(flag: Boolean) { val value: Int; init { when { flag -> TARGET = 1; else -> TARGET = 2 } } }",
        "class Box { val value: Int; init { val x = 1 }; init { TARGET = 2 } }",
        "class Box { val value: Int; constructor() { TARGET = 1 } }",
        "class Box { val value: Int; constructor(flag: Boolean) { if (flag) TARGET = 1 else TARGET = 2 } }",
        "class Box { val value: Int; constructor() { TARGET = 1 }; constructor(x: Int) { TARGET = x } }",
        "class Box { val value: Int; constructor() : this(1) {}; constructor(x: Int) { TARGET = x } }",
        "class Box { val value: Int; constructor(x: Int) { TARGET = x }; constructor() : this(1) {} }",
        "class Box { val value: Int; init { TARGET = 1 }; constructor() {} }",
        "open class Base; class Box : Base { val value: Int; constructor() : super() { TARGET = 1 } }",
        "class Box() { val value: Int; init { TARGET = 1 }; constructor(x: Int) : this() {} }",
        "class Box { var value: Int = 0; init { TARGET = 1; TARGET = 2 }; constructor() { TARGET = 3 } }",
        "class Box { val value: Int; val other: Int; init { TARGET = 1; this.other = 2 } }",
        "class Box { val value: Int = 0; init { var value = 1; value = 2 } }",
        "class Box(flag: Boolean, failure: Throwable) { val value: Int; init { if (flag) { TARGET = 1; throw failure }; TARGET = 2 } }",
        "class Box { val value: Int; constructor(flag: Boolean) { if (flag) { TARGET = 1; return }; TARGET = 2 } }",
        "class Box { val value: Int; init { while (true) { TARGET = 1; break } } }",
        "class Box { val value: Int; init { do { TARGET = 1 } while (false) } }",
        "class Box { val value: Int; init { outer@ while (true) { while (true) { TARGET = 1; break@outer }; TARGET = 2 } } }",
        "class Box { val value: Int; init { try {} finally { TARGET = 1 } } }",
        "class Box { val value: Int; init { while (false) { TARGET = 1 }; TARGET = 2 } }",
        "class Box { val value: Int get() = field; init { TARGET = 1 } }",
        "class Box { val value: Int; init { var x = 0; val f = { x = 1 }; TARGET = x } }",
        "fun make() { class Box { val value: Int; init { TARGET = 1 } } }",
        "object Box { val value: Int; init { TARGET = 1 } }",
    ]

    static let rejected = [
        "class Box { val value: Int = 0; init { TARGET = 2 } }",
        "class Box { val value: Int; init { TARGET = 1; TARGET = 2 } }",
        "class Box { val value: Int; init { TARGET = 1 }; init { TARGET = 2 } }",
        "class Box(val value: Int) { init { TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1; TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1 else TARGET = 2; TARGET = 3 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) { TARGET = 1; TARGET = 2 } else TARGET = 3 } }",
        "class Box(flag: Boolean) { val value: Int; init { when (flag) { true -> TARGET = 1; false -> TARGET = 2 }; TARGET = 3 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1 }; init { TARGET = 2 } }",
        "class Box { val value: Int = 0; constructor() { TARGET = 1 } }",
        "class Box { val value: Int; constructor() { TARGET = 1; TARGET = 2 } }",
        "class Box { val value: Int; init { TARGET = 1 }; constructor() { TARGET = 2 } }",
        "class Box() { val value: Int; init { TARGET = 1 }; constructor(x: Int) : this() { TARGET = x } }",
        "class Box { val value: Int; constructor() : this(1) { TARGET = 2 }; constructor(x: Int) { TARGET = x } }",
        "class Box { val value: Int; constructor(x: Int) { TARGET = x }; constructor() : this(1) { TARGET = 2 } }",
        "class Box { val value: Int; constructor() : this(1) { TARGET = 2 }; constructor(x: Int) : this(x, true) {}; constructor(x: Int, flag: Boolean) { TARGET = x } }",
        "class Box { val value: Int; constructor() : this(true) { TARGET = 2 }; constructor(flag: Boolean) { if (flag) { TARGET = 1; return }; TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { while (flag) { TARGET = 1 } } }",
        "class Box(flag: Boolean) { val value: Int; init { do { TARGET = 1 } while (flag) } }",
        "class Box(flag: Boolean) { val value: Int; init { while (flag) { TARGET = 1; break }; TARGET = 2 } }",
        "class Box { val value: Int; init { try { TARGET = 1 } finally { TARGET = 2 } } }",
        "class Box { val value: Int; init { try { TARGET = 1 } catch (e: Throwable) { TARGET = 2 } } }",
        "class Box { val value: Int; init { val f = { TARGET = 1 }; TARGET = 2 } }",
        "class Box { val value: Int; init { fun f() { TARGET = 1 }; TARGET = 2 } }",
        "fun make() { class Box { val value: Int; init { TARGET = 1; TARGET = 2 } } }",
        "class Box { val value: Int; constructor() { TARGET = 1; return; TARGET = 2 } }",
        "class Box(failure: Throwable) { val value: Int = 0; init { throw failure; TARGET = 1 } }",
        "class Box { val value: Int = 0; init { while (false) { TARGET = 1 } } }",
        "class Box { val value: Int get() = 0; init { TARGET = 1 } }",
        "class Box { init { TARGET = 1 }; val value: Int = 2 }",
        "class Box { val value: Int; init { value = 1; this.value = 2 } }",
        "object Box { val value: Int = 0; init { TARGET = 1 } }",
        "fun make() = object { val value: Int; init { value = 1; this.value = 2 } }",
        "class Box { val value: Int get() { val field = 0; return field }; init { TARGET = 1 } }",
    ]

    @Test(arguments: accepted, ["value", "this.value", "this@Box.value"])
    func acceptsInitialization(source: String, target: String) throws {
        try check(source.replacingOccurrences(of: "TARGET", with: target), rejects: false)
    }

    @Test(arguments: rejected, ["value", "this.value", "this@Box.value"])
    func rejectsReassignment(source: String, target: String) throws {
        try check(source.replacingOccurrences(of: "TARGET", with: target), rejects: true)
    }

    @Test
    func nestedLoopsWithoutFieldWritesDoNotRevisitEveryPath() throws {
        var body = ""
        for _ in 0 ..< 22 { body = "while (flag) { \(body) }" }
        try check("class Box(flag: Boolean) { val value: Int = 0; init { \(body) } }", rejects: false)
    }

    @Test
    func nestedFinallyWithoutFieldWritesReusesEquivalentStates() throws {
        var body = ""
        for _ in 0 ..< 22 { body = "try { if (flag) throw failure } finally { \(body) }" }
        try check("class Box(flag: Boolean, failure: Throwable) { val value: Int = 0; init { \(body) } }", rejects: false)
    }

    private func check(_ source: String, rejects: Bool) throws {
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            if rejects {
                #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0014" }, "\(source): \(errors)")
                #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0014" || $0.code == "KSWIFTK-SEMA-0424" }, "\(source): \(errors)")
            } else {
                #expect(errors.isEmpty, "\(source): \(errors)")
            }
        }
    }
}

@Suite
struct AccessorBodiedInferredPropertyPrecheckTests {
    @Test
    func customSetterInferredMemberPublishesTypeForEarlierReader() throws {
        let source = """
        class TrieNode<E> {
            fun containsAll(otherNode: TrieNode<E>, shift: Int): Boolean = true
        }
        class PersistentHashSet<E>(val node: TrieNode<E>) : HashSet<E>() {
            override fun containsAll(elements: Collection<E>): Boolean {
                if (elements is PersistentHashSetBuilder) {
                    return node.containsAll(elements.node, 0)
                }
                return false
            }
        }
        class PersistentHashSetBuilder<E>(set: PersistentHashSet<E>) : HashSet<E>() {
            var node = set.node
                private set(value) { field = value }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the earlier member reader to see TrieNode<E>, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let node = try #require(sema.symbols.lookup(
            fqName: ["PersistentHashSetBuilder", "node"].map(interner.intern)
        ))
        let trieNode = try #require(sema.symbols.lookup(
            fqName: ["TrieNode"].map(interner.intern)
        ))
        guard case let .classType(classType) = sema.types.kind(of: sema.symbols.propertyType(for: node) ?? sema.types.errorType) else {
            Issue.record("Expected PersistentHashSetBuilder.node to keep a nominal TrieNode type")
            return
        }
        #expect(classType.classSymbol == trieNode)
    }

    @Test
    func customGetterInferredMemberPublishesTypeForEarlierReader() throws {
        let source = """
        class TrieNode<E> {
            fun containsAll(otherNode: TrieNode<E>, shift: Int): Boolean = true
        }
        class PersistentHashSet<E>(val node: TrieNode<E>) : HashSet<E>() {
            override fun containsAll(elements: Collection<E>): Boolean {
                if (elements is PersistentHashSetBuilder) {
                    return node.containsAll(elements.node, 0)
                }
                return false
            }
        }
        class PersistentHashSetBuilder<E>(set: PersistentHashSet<E>) : HashSet<E>() {
            var node = set.node
                get() = field
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the earlier member reader to see TrieNode<E>, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func topLevelAccessorBodiedInferredPropertyPublishesType() throws {
        let source = """
        class Holder(val x: Int)
        fun read(): Int = node.x
        var node = Holder(42)
            set(value) { field = value }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the earlier top-level reader to see Holder, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func accessorBodiesStillReportTheirOwnDiagnostics() throws {
        let source = """
        class Box(val value: Int)
        class Bag(set: Box) {
            var node = set
                set(value) { missingCall() }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error })
    }
}

@Suite
struct CustomGetterTypeRegressionTests {
    @Test
    func blockGetterPreservesDeclaredPropertyTypeAtCallSite() throws {
        let ctx = try semaContext(from: """
        class C(val p: String) {
            val c: String get() { return p }
        }
        fun main() { println(C("/a").c.length) }
        """, includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func blockGetterReturnTypeIsAvailableWithoutExpectedType() throws {
        let ctx = try semaContext(from: """
        val allDone get(): Boolean { return true }
        fun inferred() = allDone
        fun negated() = !allDone
        fun stringified() = allDone.toString()
        """, includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("allDone"))
        #expect(sema.symbols.propertyType(for: property) == sema.types.booleanType)
    }

    @Test
    func trailingLambdaGetterPreservesCallAndDeclaredPropertyType() throws {
        let ctx = try semaContext(from: """
        class C(private val p: String) {
            val c: List<String> get() = p.split("/").filter { it.isNotEmpty() }
        }
        fun main() { println(C("/a/b").c.size) }
        """, includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }
}

/// kotlinc requires an explicit getter return type to equal the property
/// type exactly ("getter return type must be equal to the type of the
/// property"), including nullability. The compiler must reject mismatches
/// instead of silently compiling them.
@Suite
struct GetterReturnTypeMatchTests {
    private func semaErrors(_ source: String) throws -> [Diagnostic] {
        var errors: [Diagnostic]?
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        }
        return try #require(errors)
    }

    @Test(arguments: [
        // Different nominal types.
        "class A { val x: Int get(): String = \"oops\" }",
        "class A { val x: Any get(): String = \"oops\" }",
        // Nullability must match exactly.
        "class A { val x: Int? get(): Int = 1 }",
        "class A { val x: Int get(): Int? = 1 }",
    ])
    func rejectsGetterReturnTypeMismatch(source: String) throws {
        let errors = try semaErrors(source)
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0469" }, "\(errors)")
    }

    @Test(arguments: [
        "class A { val x: Int get(): Int = 1 }",
        "class A { val x: Int? get(): Int? = null }",
        "class A { val x get(): String = \"ok\" }",
        "class A { val x: String get(): String = \"ok\" }",
    ])
    func acceptsMatchingGetterReturnType(source: String) throws {
        let errors = try semaErrors(source)
        #expect(errors.isEmpty, "\(errors)")
    }
}
