@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct PlatformUnitTests {
    @Test
    func unitJavaBoundariesAreAcceptedAndCheckedSelectively() throws {
        let ctx = try semaContext(from: """
        import java.util.LinkedList
        fun tail(q: LinkedList<Unit>): Unit = q.peekLast()
        fun take(value: Unit) {}
        fun <T> identity(value: T): T = value
        fun main() {
            val q = LinkedList<Unit>(); q.add(Unit)
            val local: Unit = q.peekLast()
            val nullable: Unit? = q.peekLast()
            take(q.peekLast())
            take(local)
            identity(local)
            println(q.peekLast())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let assertions = sema.bindings.platformNullAssertionTypes.filter { isUserSourceExpr($0.key, in: ctx) }
        #expect(assertions.count == 2)
        #expect(assertions.values.allSatisfy { $0 == sema.types.unitType })
        #expect(sema.bindings.unitReturnCoercionExprs.filter { isUserSourceExpr($0, in: ctx) }.count == 1)
    }

    @Test
    func platformUnitRetainsFlexibleBoundsAndSubstitution() {
        let types = TypeSystem()
        let platform = types.withNullability(.platformType, for: types.unitType)
        let nullable = types.makeNullable(types.unitType)
        #expect(platform != nullable)
        #expect(types.nullability(of: platform) == .platformType)
        #expect(!types.isDefinitelyNonNull(platform))
        #expect(types.makeNonNullable(platform) == types.unitType)
        #expect(types.makeNullable(platform) == nullable)
        #expect(types.withNullability(.platformType, for: nullable) == platform)
        #expect(types.isSubtype(platform, types.unitType))
        #expect(types.isSubtype(platform, nullable))
        #expect(types.isSubtype(platform, types.anyType))
        #expect(types.isSubtype(types.unitType, platform))
        #expect(types.isSubtype(nullable, platform))
        #expect(types.isSubtype(types.nullableNothingType, platform))
        #expect(!types.isSubtype(nullable, types.unitType))
        #expect(!types.isSubtype(types.intType, platform))
        #expect(!types.isSubtype(platform, types.intType))
        #expect(types.renderType(platform) == "Unit!")
        let parameter = SymbolID(rawValue: 100)
        let variable = TypeVarID(rawValue: 0)
        let flexible = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .platformType)))
        #expect(types.substituteTypeParameters(in: flexible, substitution: [variable: types.unitType],
                                              typeVarBySymbol: [parameter: variable]) == platform)
        #expect(types.substituteTypeParameters(in: flexible, substitution: [variable: nullable],
                                              typeVarBySymbol: [parameter: variable]) == nullable)
    }

    @Test
    func unitMetadataRetainsPlatformWithoutChangingABI() throws {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let name = interner.intern("platformUnit")
        let function = symbols.define(kind: .function, name: name, fqName: [name],
                                      declSite: nil, visibility: .public)
        let platform = types.withNullability(.platformType, for: types.unitType)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: platform), for: function)
        let symbol = try #require(symbols.symbol(function))
        #expect(NameMangler().mangledSignature(for: symbol, symbols: symbols, types: types) == "F0<Q<U>>")
        let records = MetadataEncoder().buildRecords(symbols: symbols, types: types,
            moduleName: "UnitContract", interner: interner, functionLinkNames: [:])
        let token = try #require(records.first { $0.fqName == "platformUnit" }?.typeSignature)
        #expect(token == "F0<P<U>>")
        let imported = try #require(DataFlowSemaPhase().decodeImportedTypeSignature(
            token: token, symbols: symbols, types: types, interner: interner,
            diagnostics: DiagnosticEngine(), metadataPath: "unit.kklib", ownerFQName: [name]
        ))
        guard case let .functionType(signature) = types.kind(of: imported) else {
            Issue.record("Expected imported callable type")
            return
        }
        #expect(signature.returnType == platform)
        #expect(types.displayName(of: platform, symbols: symbols, interner: interner) == "Unit!")
    }
}

@Suite
struct IntersectionTypeFlowTests {

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            // testIntersectionWithAnyMakesTypeParamDefinitelyNonNull
            """
            package sample0

                    fun <T : Any?> identity(x: T & Any): T & Any = x

            """,
            // testDefinitelyNonNullIntersectionReceiverSupportsDirectAndSafeCalls
            """
            package sample1

                    fun Any.id(): Int = 1

                    fun <T : Any?> direct(x: T & Any): Int = x.id()
                    fun <T : Any?> safe(x: T & Any): Int? = x?.id()

            """,
            // testIntersectionParameterInferenceAtCallSite
            """
            package sample2

                    fun Any.idTag(): Int = 7

                    fun <T : Any?> directValue(x: T & Any): Int = x.idTag()
                    fun <T : Any?> safeValue(x: T & Any): Int? = x?.idTag()

                    fun main() {
                        println(directValue("hello"))
                        println(safeValue("world"))
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            let ast = try #require(ctx.ast)

            let sema = try #require(ctx.sema)

            let interner = ctx.interner

            // === testIntersectionWithAnyMakesTypeParamDefinitelyNonNull ===

            do {

                let sample0Path = paths[0]



                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                // Exclude bundled stdlib source (e.g. kotlin.random.Random's own `x`
                // field, KSP-466) so this only matches the test's own fixture,
                // regardless of how many other `x`-named declarations the stdlib has.
                let xRef = try #require(firstExprID(in: ast, path: sample0Path, ctx: ctx) { exprID, expr in
                    guard case let .nameRef(name, _) = expr,
                          name == interner.intern("x"),
                          let range = ast.arena.exprRange(exprID)
                    else { return false }
                    return !ctx.sourceManager.path(of: range.start.file).hasPrefix("__bundled_")
                })
                let xType = try #require(sema.bindings.exprType(for: xRef))

                guard case let .intersection(parts) = sema.types.kind(of: xType) else {
                    Issue.record("Expected intersection type for `x`, got \(sema.types.kind(of: xType))")
                    return
                }

                let hasAny = parts.contains { sema.types.kind(of: $0) == .any(.nonNull) }
                let hasTypeParam = parts.contains {
                    if case .typeParam = sema.types.kind(of: $0) {
                        return true
                    }
                    return false
                }

                #expect(hasAny)
                #expect(hasTypeParam)
                #expect(sema.types.isDefinitelyNonNull(xType))
                #expect(sema.types.nullability(of: xType) == .nonNull)
                #expect(!sample0Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(sample0Diagnostics.map(\.code))")

            }

            // === testDefinitelyNonNullIntersectionReceiverSupportsDirectAndSafeCalls ===

            do {

                let sample1Path = paths[1]


                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                let directCall = try #require(firstExprID(in: ast, path: sample1Path, ctx: ctx) { _, expr in
                    guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
                    return callee == interner.intern("id")
                })
                let safeCall = try #require(firstExprID(in: ast, path: sample1Path, ctx: ctx) { _, expr in
                    guard case let .safeMemberCall(_, callee, _, _, _) = expr else { return false }
                    return callee == interner.intern("id")
                })

                #expect(sema.bindings.exprType(for: directCall) == sema.types.intType)
                #expect(
                    sema.bindings.exprType(for: safeCall) == sema.types.makeNullable(sema.types.intType)
                )
                #expect(!sample1Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(sample1Diagnostics.map(\.code))")

            }

            // === testIntersectionParameterInferenceAtCallSite ===

            do {

                let sample2Path = paths[2]


                let sample2Diagnostics = diagnosticsForPath(sample2Path, in: ctx)

                assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sample2Diagnostics)
                #expect(!sample2Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(sample2Diagnostics.map(\.code))")

            }

        }
    }

    @Test
    func testSubstitutedDnnMemberPropertyAndComponentRemainNarrow() throws {
        let sources: [String] = [
            """
            package dnn

            data class Some<T>(val data: T & Any)
            fun typedProperty(x: Some<String?>): String = x.data
            fun typedComponent(x: Some<String?>): String = x.component1()
            fun anyExpectedType(x: Some<String?>): Any = x.data
            """,
            """
            package sourcecontrol

            data class TypedSource(val data: String)
            fun typedSource(x: TypedSource): String = x.data
            """,
            """
            package nullablecontrol

            class Plain<T>(val data: T)
            fun nullableProperty(x: Plain<String?>): String? = x.data
            fun invalidStringProperty(x: Plain<String?>): String = x.data
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)

            let dnnErrors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(dnnErrors.isEmpty, "Unexpected DNN diagnostics: \(dnnErrors.map(\.code))")

            let propertyReads = memberCallExprIDs(
                named: "data", in: ast, path: paths[0], ctx: ctx, interner: ctx.interner
            )
            #expect(propertyReads.count == 2)
            for read in propertyReads {
                let type = try #require(sema.bindings.exprType(for: read))
                #expect(sema.types.isSubtype(type, sema.types.stringType))
            }

            let componentCalls = memberCallExprIDs(
                named: "component1", in: ast, path: paths[0], ctx: ctx, interner: ctx.interner
            )
            #expect(componentCalls.count == 1)
            for call in componentCalls {
                let type = try #require(sema.bindings.exprType(for: call))
                #expect(
                    type != sema.types.errorType && sema.types.isSubtype(type, sema.types.stringType),
                    "Expected component1() to return String, got \(sema.types.renderType(type))"
                )
            }

            let sourceErrors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            #expect(sourceErrors.isEmpty, "Unexpected typed-source diagnostics: \(sourceErrors.map(\.code))")

            let nullableReads = memberCallExprIDs(
                named: "data", in: ast, path: paths[2], ctx: ctx, interner: ctx.interner
            )
            #expect(nullableReads.count == 2)
            for read in nullableReads {
                let type = try #require(sema.bindings.exprType(for: read))
                #expect(sema.types.isSubtype(type, sema.types.makeNullable(sema.types.stringType)))
                #expect(!sema.types.isSubtype(type, sema.types.stringType))
            }

            let nullableErrors = diagnosticsForPath(paths[2], in: ctx).filter { $0.severity == .error }
            #expect(nullableErrors.map(\.code) == ["KSWIFTK-SEMA-0469"])
        }
    }

}

@Suite
struct WaiterClosedResumeTests {
    // The upstream continuation member requires two arguments. The bundled
    // version supplies a default, so using that API would miss the extension
    // receiver's contribution to the nested generic factory's expected type.
    @Test(arguments: [false, true])
    func starProjectedWaiterResumesNestedClosedResult(bundledAPI: Bool) throws {
        let implementationVariance = bundledAPI ? "" : "in "
        let cancellationDefault = bundledAPI ? " = null" : ""
        let ctx = try semaContext(from: """
        package waiter
        import waiter.ChannelResult.Companion.closed

        interface Waiter
        interface Continuation<in T> {
            fun resumeWith(value: T)
        }
        fun <T> Continuation<T>.resume(value: T) = resumeWith(value)
        interface CancellableContinuation<in T> : Continuation<T> {
            fun resume(value: T, onCancellation: ((Throwable) -> Unit)?\(cancellationDefault))
        }
        abstract class CancellableContinuationImpl<\(implementationVariance)T> : CancellableContinuation<T>, Waiter
        class ChannelResult<out T> {
            companion object {
                fun <E> closed(cause: Throwable?): ChannelResult<E> = ChannelResult()
            }
        }
        class ReceiveCatching<E>(val cont: CancellableContinuationImpl<ChannelResult<E>>) : Waiter by cont
        class BufferedChannel<E>(val closeCause: Throwable?) {
            fun Waiter.resumeWaiterOnClosedChannel() {
                when (this) {
                    is ReceiveCatching<*> -> cont.resume(closed(closeCause))
                }
            }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let calleePath = bundledAPI
            ? ["waiter", "CancellableContinuation", "resume"]
            : ["waiter", "resume"]
        let resume = try #require(sema.symbols.lookup(
            fqName: calleePath.map(ctx.interner.intern)
        ))
        let binding = try #require(sema.bindings.callBindings.values.first {
            $0.chosenCallee == resume
        })
        #expect(binding.substitutedTypeArguments.count == 1)
        let resultType = try #require(binding.substitutedTypeArguments.first)
        guard case let .classType(resultClass) = sema.types.kind(of: resultType) else {
            Issue.record("Expected ChannelResult as resume's inferred type argument")
            return
        }
        #expect(sema.symbols.symbol(resultClass.classSymbol)?.fqName ==
            ["waiter", "ChannelResult"].map(ctx.interner.intern))
    }
}

/// KUU-3940: native.concurrent freezing compatibility APIs must remain
/// available to consumers that emit a library against the bundled stdlib.
@Suite
struct NativeConcurrentFreezingImportTests {
    @Test
    func nativeConcurrentFreezingImportsResolveForLibraryCompilation() throws {
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        package kotlinx.atomicfu

        import kotlin.native.concurrent.ensureNeverFrozen
        import kotlin.native.concurrent.isFrozen

        fun traceBaseUsesLegacyFreezingApi(value: Any): Boolean {
            value.ensureNeverFrozen()
            return value.isFrozen
        }
        """

        let context = try semaContext(from: source, moduleName: "KUU3940AtomicfuConsumer", emit: .library, includeStdlib: true)
        #expect(
            context.errorDiagnostics.isEmpty,
            "Expected native.concurrent freezing imports to resolve, got: \(context.errorDiagnostics)"
        )
    }
}

/// KUU-1666: `.value` must retain the receiver's generic referent type while
/// the legacy extension import and star projection remain source-compatible.
@Suite
struct WeakReferenceValueTypeTests {
    @Test
    func valuePropertyKeepsReferentType() throws {
        TestStdlibCache.shared.prepare()

        let context = try semaContext(
            from: """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.ref.WeakReference
        import kotlin.native.ref.clear
        import kotlin.native.ref.value

        class Box(val n: Int)

        fun readBox(reference: WeakReference<Box>): Int? = reference.value?.n
        fun readString(reference: WeakReference<String>): String? = reference.value
        fun readStarProjected(reference: WeakReference<*>): Any? = reference.value
        fun readGenericGet(reference: WeakReference<String>): String? = reference.get()
        fun clearStarProjected(reference: WeakReference<*>) { reference.clear() }
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct DefinitelyNonNullNullableBoundSubtypeTests {
    @Test
    func ordinaryReturnAndArgumentUseNonNullBound() throws {
        let source = """
            open class Box(val measure: Int)
            fun consumeBox(x: Box): Int = x.measure
            fun consumeNumber(x: Number): Number = x
            fun consumeString(x: String): Int = x.length
            fun <T : Number?> numberReturn(x: T): Number = x!!
            fun <T : Number?> numberArgument(x: T): Number = consumeNumber(x!!)
            fun <T : Number?> numberExplicitDnn(x: T & Any): Number = x
            fun <T : Number?> numberJoin(x: T): Number = x ?: 1
            fun <T : Box?> nominalReturn(x: T): Box = x!!
            fun <T : Box?> nominalArgument(x: T): Int = consumeBox(x!!)
            fun <T : String?> stringReturn(x: T): String = x!!
            fun <T : String?> stringArgument(x: T): Int = consumeString(x!!)
            fun <U : Box?, T : U> dependentReturn(x: T): Box = x!!
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rawNullableAndUnrelatedBoundsRemainRejected() throws {
        let source = """
            open class Box
            fun consumeNumber(x: Number): Number = x
            fun <T : Number?> rawReturn(x: T): Number = x
            fun <T : Number?> rawArgument(x: T): Number = consumeNumber(x)
            fun <T : Number?> unrelated(x: T & Any): String = x
            fun <T : Any?> unconstrained(x: T & Any): Box = x
            """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code).sorted() == ["KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0469",
            "KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0473"])
    }

    @Test(arguments: [false, true])
    func safeAndAssertedStringBoundReceivesOrdinaryLength(bundled: Bool) throws {
        let source = """
            fun <T : String?> safeLength(x: T): Int? = x?.length
            fun <T : String?> assertedLength(x: T): Int = x!!.length
            """
        let ctx = if bundled {
            try semaContext(from: source, bundledStdlibFiles: [
                "kotlin/String.kt", "kotlin/CharSequence.kt", "kswiftk/internal/RuntimePrimitives.kt"
            ])
        } else {
            try semaContext(from: source, includeStdlib: false)
        }
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
