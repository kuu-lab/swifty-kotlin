@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericGetterNullableTraversalTests {
    @Test
    func inferredNestedNodeReturnPreservesNullableGetterTraversal() throws {
        let ctx = try semaContext(from: """
        class Chain<T>(private var head:Node<T>?) {
        val list:List<T> get(){val nodes=mutableListOf<T>();var node=head;while(node!=null){val value=node.value();if(value!=null)nodes.add(value);node=node.next()};return nodes}
        class Node<T>(private var value:T?=null,private var previous:Node<T>?=null,private var next:Node<T>?=null){fun next()=next;fun previous()=previous;fun value()=value}}
        fun main(){val tail=Chain.Node(value=2);val head=Chain.Node(value=1,next=tail);println(Chain(head).list)}
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let chainSymbol = try #require(ctx.symbol("Chain"))
        let chainParameter = try #require(sema.types.nominalTypeParameterSymbols(for: chainSymbol).first)
        let nodeSymbol = try #require(ctx.symbol("Chain.Node"))
        let nodeParameter = try #require(sema.types.nominalTypeParameterSymbols(for: nodeSymbol).first)
        let nodeArgument = sema.types.make(.typeParam(TypeParamType(symbol: nodeParameter)))
        let chainArgument = sema.types.make(.typeParam(TypeParamType(symbol: chainParameter)))

        for method in ["next", "previous"] {
            let symbol = try #require(sema.symbols.lookupAll(
                fqName: ["Chain", "Node", method].map(ctx.interner.intern)
            ).first { sema.symbols.functionSignature(for: $0) != nil })
            let returnType = try #require(sema.symbols.functionSignature(for: symbol)?.returnType)
            #expect(sema.types.nullability(of: returnType) == .nullable)
            guard case let .classType(nodeType) = sema.types.kind(of: returnType) else {
                Issue.record("Expected the inferred return type to remain Node<T>?")
                continue
            }
            #expect(nodeType.classSymbol == nodeSymbol)
            #expect(nodeType.args == [.invariant(nodeArgument)])
        }

        let calls = memberCallExprIDs(named: "next", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 1)
        for call in calls {
            let type = try #require(sema.bindings.exprType(for: call))
            #expect(sema.types.nullability(of: type) == .nullable)
            guard case let .classType(nodeType) = sema.types.kind(of: type) else {
                Issue.record("Expected the getter call to resolve to Node<T>?")
                continue
            }
            #expect(nodeType.classSymbol == nodeSymbol)
            #expect(nodeType.args == [.invariant(chainArgument)])
        }
        let locals = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .localDecl(name, _, _, _, _, _, _) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "node", isUserSourceExpr(id, in: ctx)
            else { return nil }
            return id
        }
        #expect(locals.count == 1)
        for local in locals {
            let symbol = try #require(sema.bindings.identifierSymbol(for: local))
            let type = try #require(sema.symbols.propertyType(for: symbol))
            #expect(sema.types.nullability(of: type) == .nullable)
        }
    }

    @Test(arguments: [false, true])
    func forwardAndBackwardGettersAcceptNullableReassignment(explicitReturn: Bool) throws {
        let annotation = explicitReturn ? ": Node<T>?" : ""
        let ctx = contextWithoutStdlib("""
        class Chain<T>(private var head: Node<T>?) {
            val count: Int get() {
                var node = head
                var count = 0
                while (node != null) { count++; node = node.next() }
                return count
            }
            val reversedCount: Int get() {
                var node = head
                var count = 0
                while (node != null) { count++; node = node.previous() }
                return count
            }
            fun count(): Int {
                var node = head
                var count = 0
                while (node != null) { count++; node = node.next() }
                return count
            }
            class Node<T>(private var next: Node<T>?, private var previous: Node<T>?) {
                fun next()\(annotation) = next
                fun previous()\(annotation) = previous
            }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("node = node.next(); node.next()", "KSWIFTK-SEMA-0002"),
        ("var required: Node<T> = node; required = node.next()", "KSWIFTK-SEMA-0470"),
        ("val fixed = node; fixed = node.next()", "KSWIFTK-SEMA-0014"),
    ])
    func getterStillRejectsInvalidAssignmentsAndNullableReads(body: String, expected: String) throws {
        let ctx = contextWithoutStdlib("""
        class Chain<T>(private var head: Node<T>?) {
            val count: Int get() {
                var node = head
                while (node != null) { \(body); node = null }
                return 0
            }
            class Node<T>(private var next: Node<T>?) { fun next() = next }
        }
        """)
        try? runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.contains { $0.code == expected || $0.message.contains(expected) }, "\(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0040" }, "\(errors)")
    }

    @Test
    func getterAndInitializerErrorsRemainAuthoritative() throws {
        let ctx = contextWithoutStdlib("""
        class Chain<T>(private var head: Node<T>?) {
            val wrongInitializer: Int = "wrong"
            val wrongGetter: Int get() = "wrong"
            val wrongReturn: Node<T> get() {
                var node = head
                while (node != null) { return node.next() }
                return head!!
            }
            class Node<T>(private var next: Node<T>?) { fun next() = next }
        }
        """)
        try? runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let errorLines = Set(errors.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        })
        #expect(errorLines.contains(2), "\(errors)")
        #expect(errorLines.contains(3), "\(errors)")
        #expect(errorLines.contains(6), "\(errors)")
    }

    private func contextWithoutStdlib(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

/// KSP-682: regression coverage for binding supertype type arguments when a
/// generic declaration forwards its own type parameters to a generic supertype
/// (e.g. `interface B<T> : A<T>`) or to a function-type supertype
/// (e.g. `interface C<V> : () -> V`). This capability underpins the bundled
/// Kotlin `KProperty0/1/2` shells.
@Suite(.serialized)
struct GenericInterfaceInheritanceTests {
    private static let sharedSource = """
    interface A<T> {
        fun g(): T
    }

    interface B<T> : A<T>

    fun useMember(b: B<Int>): Int = b.g()

    fun upcast(b: B<Int>): A<Int> = b

    interface Producer<V> : () -> V
    """

    private static nonisolated(unsafe) var _sharedSema: (SemaModule, StringInterner)?

    private func sharedSema() throws -> (SemaModule, StringInterner) {
        if let cached = Self._sharedSema { return cached }
        var result: (SemaModule, StringInterner)?
        try withTemporaryFile(contents: Self.sharedSource) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let diagnostics = ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | ")
            #expect(!(ctx.diagnostics.hasError), Comment(rawValue: "Expected clean resolution, got: \(diagnostics)"))
            result = (try #require(ctx.sema), ctx.interner)
        }
        let pair = try #require(result)
        Self._sharedSema = pair
        return pair
    }

    @Test func testGenericInterfaceForwardsTypeParameterToSupertype() throws {
        let (sema, interner) = try sharedSema()

        let aSymbol = try #require(sema.symbols.lookup(fqName: [interner.intern("A")]))
        let bSymbol = try #require(sema.symbols.lookup(fqName: [interner.intern("B")]))

        #expect(sema.symbols.directSupertypes(for: bSymbol).contains(aSymbol))

        let bTypeParams = sema.types.nominalTypeParameterSymbols(for: bSymbol)
        #expect(bTypeParams.count == 1)
        let bTypeParam = sema.types.make(.typeParam(TypeParamType(
            symbol: bTypeParams[0],
            nullability: .nonNull
        )))
        #expect(
            sema.symbols.supertypeTypeArgs(for: bSymbol, supertype: aSymbol) == [.invariant(bTypeParam)]
        )
    }

    @Test func testGenericInterfaceUpcastAndInheritedMemberResolve() throws {
        // Upcasting `B<Int>` to `A<Int>` and calling the inherited member both
        // require the forwarded supertype arguments to be bound.
        _ = try sharedSema()
    }

    @Test func testFunctionTypeSupertypeBindsFunctionInterface() throws {
        let (sema, interner) = try sharedSema()

        let producerSymbol = try #require(sema.symbols.lookup(fqName: [interner.intern("Producer")]))
        let function0Symbol = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "Function", "Function0"].map { interner.intern($0) }
        ))

        #expect(sema.symbols.directSupertypes(for: producerSymbol).contains(function0Symbol))

        let typeParams = sema.types.nominalTypeParameterSymbols(for: producerSymbol)
        #expect(typeParams.count == 1)
        let valueType = sema.types.make(.typeParam(TypeParamType(
            symbol: typeParams[0],
            nullability: .nonNull
        )))
        #expect(
            sema.symbols.supertypeTypeArgs(for: producerSymbol, supertype: function0Symbol) == [.out(valueType)]
        )
    }
}

@Suite
struct GenericMapReceiverUpperBoundLambdaInferenceTests {
    private static let mapStubs = """
    interface MutableMap<K, V>
    open class MutableList<T> { open fun add(value: T): Boolean = true }
    class ArrayList<T> : MutableList<T>()
    class Iterable<T>

    fun <K, V> MutableMap<K, V>.getOrPut(key: K, defaultValue: () -> V): V = defaultValue()
    """

    private func check(_ source: String) throws -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let inputs = [
            directory.appendingPathComponent("MapStubs.kt").path,
            directory.appendingPathComponent("Probe.kt").path,
        ]
        let ctx = makeCompilationContext(
            inputs: inputs, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputs[0], contents: Data(Self.mapStubs.utf8))
        _ = ctx.sourceManager.addFile(path: inputs[1], contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func mapUpperBoundSubstitutesGetOrPutDefaultValueType() throws {
        let ctx = try check("""
        fun <T, K, M : MutableMap<in K, MutableList<T>>>
            Iterable<T>.groupTo(destination: M, key: (T) -> K, item: T): M {
            destination.getOrPut(key(item)) { ArrayList() }.add(item)
            return destination
        }

        fun <T, K, M : MutableMap<K, MutableList<T>>>
            Iterable<T>.groupToInvariant(destination: M, key: (T) -> K, item: T): M {
            destination.getOrPut(key(item)) { ArrayList() }.add(item)
            return destination
        }

        fun <T> concreteMap(destination: MutableMap<String, MutableList<T>>) {
            destination.getOrPut("key") { ArrayList() }
        }

        fun <T, K> typedDefault(
            destination: MutableMap<in K, MutableList<T>>,
            key: K,
            fallback: () -> MutableList<T>
        ) {
            destination.getOrPut(key) { fallback() }
        }
        """)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        """
        fun <T, K, M : MutableMap<K, MutableList<T>>> rejectKey(
            destination: M, key: Any
        ) {
            destination.getOrPut(key) { ArrayList() }
        }
        """,
        """
        fun <T, K, M : MutableMap<K, MutableList<T>>> rejectValue(
            destination: M, key: K
        ) {
            destination.getOrPut(key) { ArrayList<Any>() }
        }
        """,
    ])
    func incompatibleKeyOrValueRemainsRejected(_ declaration: String) throws {
        let ctx = try check(declaration)

        #expect(ctx.diagnostics.hasError, "Expected the incompatible Map type to be rejected")
    }
}

/// `this is List` (no explicit type argument) on a value already known to be
/// `Iterable<T>` must narrow to `List<T>`, not an under-specified `List` with
/// no type arguments -- List's declared path to Iterable
/// (`List<out E> : Collection<E>`, `Collection<E> : Iterable<E>`) passes the
/// same type parameter straight through, so a value that is both `Iterable<T>`
/// and a `List` can only be a `List<T>`.
///
/// Without this, a generic extension like `fun <T> Iterable<T>.elementAt(...):
/// T { if (this is List) { val list = this; return list[index] } ... }`
/// infers `list[index]`'s type as `Any` instead of `T`, which used to go
/// unnoticed only because a plain top-level `return` was never checked
/// against its function's declared return type unless it sat inside a lambda.
@Suite
struct GenericSupertypeSmartCastNarrowingTests {
    @Test func testImmutableCharInitializerPreservesDeclaredComparableType() throws {
        let ctx = try semaContext(from: """
        fun probe(): Int {
            val value: Comparable<Char> = 'z'
            return value.compareTo('a')
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return ctx.interner.resolve(callee) == "compareTo"
        })
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.externalLinkName(for: chosen) == runtimeABIName(.comparableCompareTo))
        guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call) else {
            Issue.record("Expected member call")
            return
        }
        let local = try #require(sema.bindings.identifierSymbol(for: receiver))
        #expect(sema.bindings.exprType(for: receiver) == sema.symbols.propertyType(for: local))
        #expect(sema.bindings.exprType(for: receiver) != sema.types.charType)
    }

    @Test func testPrimitiveInitializerDoesNotNarrowMutableOrNullInitializers() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            var value: Any = 'z'
            value = 42
            val missing: String? = null
            println(missing?.length)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testExplicitScalarDeclarationsDoNotGainPrimitiveMembers() throws {
        let ctx = try semaContext(from: """
        fun probe(): Int {
            val character: Any = 'z'
            val integer: Any = 42
            return character.code + integer.compareTo(0)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func testSmartCastToUnparameterizedSubtypePreservesSharedTypeParameter() throws {
        let ctx = try semaContext(from: [
            """
            package sample0
            fun <T> myElementAt(iterable: Iterable<T>, index: Int): T {
                if (iterable is List) {
                    val list = iterable
                    return list[index]
                }
                throw NoSuchElementException()
            }
            fun main() {
                println(myElementAt(listOf(1, 2, 3), 1))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// Same gap, surfacing through a `when`-subject `is` check instead of a
    /// plain `if`: `fun <T> Iterable<T>.single(): T { when (this) { is List
    /// -> return this.single() ... } }` is the exact shape the bundled
    /// stdlib uses, and it is handled by a separate code path
    /// (narrowedStateForIsCheck/narrowedStateForConditionSymbol in
    /// Analysis.swift) from the plain `if (x is List)` case above.
    @Test func testWhenSubjectIsCheckPreservesSharedTypeParameter() throws {
        let ctx = try semaContext(from: [
            """
            package sample2
            fun <T> myFirst(iterable: Iterable<T>): T {
                when (iterable) {
                    is List -> return iterable[0]
                    else -> throw NoSuchElementException()
                }
            }
            fun main() {
                println(myFirst(listOf(1, 2, 3)))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testSmartCastToChannelFlowKeepsFunctionTypeParameter() throws {
        // Mirrors kotlinx-coroutines Share.kt `configureSharing`: `this is
        // ChannelFlow` on `Flow<T>` must narrow through the invariant
        // `FusibleFlow` hop to `ChannelFlow<T>` so `dropChannelOperators()`
        // returns `Flow<T>?` and the `SharingConfig` call type-checks
        // (KUU-4256).
        let ctx = try semaContext(from: [
            """
            package sample3
            interface Flow<out T>
            interface FusibleFlow<T> : Flow<T>
            abstract class ChannelFlow<T>(
                val context: Any,
                val capacity: Int,
                val onBufferOverflow: Int
            ) : FusibleFlow<T> {
                open fun dropChannelOperators(): Flow<T>? = null
            }
            class SharingConfig<T>(
                val upstream: Flow<T>,
                val extraBufferCapacity: Int,
                val onBufferOverflow: Int,
                val context: Any
            )
            fun <T> Flow<T>.configureSharing(): SharingConfig<T> {
                if (this is ChannelFlow) {
                    val upstream = dropChannelOperators()
                    if (upstream != null) {
                        return SharingConfig(
                            upstream = upstream,
                            extraBufferCapacity = when (capacity) {
                                -2, -1, 0 -> when {
                                    onBufferOverflow == 0 -> if (capacity == 0) 0 else 1
                                    else -> 0
                                }
                                else -> capacity
                            },
                            onBufferOverflow = onBufferOverflow,
                            context = context
                        )
                    }
                }
                return SharingConfig(this, 0, 0, Any())
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testOrdinaryUnrelatedIsCheckStillNarrowsWithoutTypeArgs() throws {
        // A non-generic `is` check (no shared type parameter to recover)
        // must keep behaving exactly as before: narrow to the plain target
        // type, uninfluenced by this fix.
        let ctx = try semaContext(from: [
            """
            package sample1
            fun describe(x: Any): String {
                if (x is String) {
                    return x.length.toString()
                }
                return "?"
            }
            fun main() {
                println(describe("hi"))
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}
