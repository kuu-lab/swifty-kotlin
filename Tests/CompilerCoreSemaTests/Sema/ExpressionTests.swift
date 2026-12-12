@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

// KUU-4172: `@OptIn` attached to an expression must scope to that
// expression's inference subtree — covering calls inside it, including
// `return` values and lambda bodies — without leaking into sibling
// expressions.
@Suite
struct ExpressionOptInTests {
    private static let markerPrelude = """
    @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
    annotation class LocalMarker

    @LocalMarker
    fun restricted(): Int = 1

    fun <T> runIt(block: () -> T): T = block()
    """

    @Test
    func optInOnExpressionCoversCallButNotFollowingSibling() throws {
        let source = """
        \(Self.markerPrelude)

        fun caller() {
            @OptIn(LocalMarker::class)
            restricted()
            restricted()
        }
        """
        let ctx = try semaContext(source, expecting: [.error("KSWIFTK-SEMA-OPT-IN", atLeast: true)])
        let optInDiagnostics = userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(optInDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(optInDiagnostics.allSatisfy { $0.severity == .error }, "\(ctx.diagnostics.diagnostics)")
        // The surviving diagnostic must point at the second, unannotated call.
        let siblingStart = try #require(source.range(of: "restricted()\n}", options: .backwards))
            .lowerBound
        let siblingOffset = source.utf8.distance(from: source.startIndex, to: siblingStart)
        #expect(optInDiagnostics.allSatisfy {
            ($0.primaryRange?.start.offset ?? -1) >= siblingOffset
        }, "Only the unannotated sibling should require opt-in: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func optInOnReturnExpressionCoversMemberCallChain() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class LocalMarker

        object Wrap {
            @LocalMarker
            fun wrapUnsafe(x: Int): Int = x
        }

        @LocalMarker
        fun restricted(): Int = 1

        fun caller(): Int {
            @OptIn(LocalMarker::class)
            return Wrap.wrapUnsafe(restricted())
        }
        """
        let ctx = try semaContext(source)
        #expect(userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }.isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!userDiagnostics(in: ctx).contains(where: { $0.severity == .error }),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func optInOnExpressionReachesLambdaBodyButNotSibling() throws {
        let source = """
        \(Self.markerPrelude)

        fun caller() {
            @OptIn(LocalMarker::class)
            runIt { restricted() }
            restricted()
        }
        """
        let ctx = try semaContext(source, expecting: [.error("KSWIFTK-SEMA-OPT-IN", atLeast: true)])
        let optInDiagnostics = userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(optInDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(optInDiagnostics.allSatisfy { $0.severity == .error }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func optInOnCallArgumentDoesNotCoverSiblingArgument() throws {
        let source = """
        \(Self.markerPrelude)

        fun caller(): Int {
            return runIt {
                restricted() +
                    @OptIn(LocalMarker::class) restricted() +
                    restricted()
            }
        }
        """
        let ctx = try semaContext(source, expecting: [.error("KSWIFTK-SEMA-OPT-IN", atLeast: true)])
        let optInDiagnostics = userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        // Both unannotated `restricted()` calls still require opt-in; only the
        // annotated middle argument is covered.
        #expect(optInDiagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
        #expect(optInDiagnostics.allSatisfy { $0.severity == .error }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func optInMarkersDoNotLeakAcrossDifferentMarkers() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class MarkerA
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class MarkerB

        @MarkerA fun a() {}
        @MarkerB fun b() {}

        fun caller() {
            @OptIn(MarkerA::class)
            a()
            b()
        }
        """
        let ctx = try semaContext(source, expecting: [.error("KSWIFTK-SEMA-OPT-IN", atLeast: true)])
        let optInDiagnostics = userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(optInDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(optInDiagnostics.first?.message.contains("MarkerB") == true,
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nestedOptInExpressionKeepsOuterMarkers() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class MarkerA
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class MarkerB

        @MarkerA fun a() {}
        @MarkerB fun b() {}

        fun <T> runIt(block: () -> T): T = block()

        fun caller() {
            @OptIn(MarkerA::class)
            runIt {
                @OptIn(MarkerB::class)
                b()
                a()
            }
        }
        """
        let ctx = try semaContext(source)
        #expect(userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }.isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!userDiagnostics(in: ctx).contains(where: { $0.severity == .error }),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func warningLevelMarkerAnnotatedCallIsSilentAndSiblingWarns() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarnMarker

        @WarnMarker
        fun warnRestricted() {}

        fun warnCaller() {
            @OptIn(WarnMarker::class)
            warnRestricted()
            warnRestricted()
        }
        """
        let ctx = try semaContext(source, expecting: [.warning("KSWIFTK-SEMA-OPT-IN", atLeast: true)])
        let optInDiagnostics = userDiagnostics(in: ctx).filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(optInDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(optInDiagnostics.allSatisfy { $0.severity == .warning }, "\(ctx.diagnostics.diagnostics)")
    }

    private func semaContext(
        _ source: String,
        expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try CompilerTestSupport.semaContext(from: source, expecting: expected, includeStdlib: false)
    }

    private func userDiagnostics(in context: CompilationContext) -> [Diagnostic] {
        context.diagnostics.diagnostics.filter { diagnostic in
            diagnostic.primaryRange.map {
                context.sourceManager.origin(of: $0.start.file) == .user
            } == true
        }
    }
}

/// An expression-body function without a return type annotation starts with the
/// non-null header placeholder `Any`. That placeholder must neither constrain the
/// body (expected type / subtype bound) nor leak into the inferred signature, so a
/// nullable body such as `fun g() = f()` with `f(): Any?` must type-check.
@Suite
struct ExpressionBodyNullableInferredReturnTests {
    private func inferredReturnType(
        of name: String,
        in source: String
    ) throws -> (TypeID, SemaModule, CompilationContext) {
        let ctx = try semaContext(from: source, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let fqName = [ctx.interner.intern(name)]
        let symbol = try #require(sema.symbols.lookupAll(fqName: fqName).first)
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        return (signature.returnType, sema, ctx)
    }

    @Test
    func testInferredAnyNullableReturnFromCall() throws {
        let (returnType, sema, ctx) = try inferredReturnType(of: "g", in: """
        fun f(): Any? = null
        fun g() = f()
        """)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        #expect(returnType == sema.types.nullableAnyType)
    }

    @Test
    func testInferredNullableReturnFromInlineGenericCall() throws {
        let (returnType, sema, ctx) = try inferredReturnType(of: "k", in: """
        inline fun <T> h(x: T): Any? = x
        fun k() = h(1)
        """)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        #expect(returnType == sema.types.nullableAnyType)
    }

    @Test
    func testInferredNullableIntReturnFromCall() throws {
        let (returnType, sema, ctx) = try inferredReturnType(of: "g2", in: """
        fun f2(): Int? = null
        fun g2() = f2()
        """)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        #expect(returnType == sema.types.make(.primitive(.int, .nullable)))
    }

    @Test
    func testNullableExplicitTypeArgumentsPreserveInferredReturnTypes() throws {
        let (returnType, sema, ctx) = try inferredReturnType(of: "f", in: """
        fun <X> makeIt(x: X): X = x
        fun f() = makeIt<Int?>(null)
        fun inferred() = makeIt(null)
        class P<T : Any> {
            fun g() = makeIt<T?>(null)
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(returnType == sema.types.makeNullable(sema.types.intType))

        let inferred = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("inferred")]))
        #expect(sema.symbols.functionSignature(for: inferred)?.returnType == sema.types.nullableNothingType)

        let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("P")]))
        let typeParameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
        let member = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("P"), ctx.interner.intern("g")]))
        #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.make(.typeParam(
            TypeParamType(symbol: typeParameter, nullability: .nullable)
        )))
    }

    @Test
    func testExplicitNonNullReturnStillRejectsNullableBody() throws {
        let ctx = makeContextFromSource("""
        fun f(): Any? = null
        fun g(): Any = f()
        """, includeStdlib: true)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error })
    }
}

/// KUU-2365: an expression body may put the `if` else-branch expression on the
/// line after `else`, including when the declared return type is explicit.
@Suite
struct ExpressionBodyElseBranchNewlineTests {

    @Test
    func newlineElseBranchKeepsExpressionBodiesAndExistingContrasts() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [
            """
            package kuu2365

            class JSONObject {
                class Builder {
                }
                class Property {
                }
                companion object {
                    val EMPTY = JSONObject()
                    fun build(size: Int, block: Builder.() -> Unit): JSONObject = JSONObject()
                }
            }

            fun Map<String, Int?>.toJSONObject(): JSONObject = if (isEmpty()) JSONObject.EMPTY else
                JSONObject.build(size = size) {}

            fun JSONObject(vararg items: Pair<String, Int?>): JSONObject =
                if (items.isEmpty()) JSONObject.EMPTY else
                    JSONObject.build(size = items.size) {}

            fun JSONObject(vararg properties: JSONObject.Property): JSONObject =
                if (properties.isEmpty()) JSONObject.EMPTY else
                    JSONObject.build(size = properties.size) {}

            fun explicitSameLine(x: Boolean): Int = if (x) 0 else 1

            fun blockBody(x: Boolean): Int {
                return if (x) 0 else
                    1
            }

            fun inferred(x: Boolean) = if (x) 0 else
                1
            """
        ], allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ExpressionSetterElvisTests {
    @Test
    func genericSetterResolvesImplicitLambdaParameter() throws {
        let bodies = [
            "p?.let { stored = it } ?: run { flag = true }",
            "p?.let { stored = it; flag = false } ?: run { flag = true }",
            "p?.let { stored = it } ?: Unit",
            "p?.let { stored = it; flag = false } ?: Unit",
        ]
        var sources = bodies.enumerated().map { index, body in
            """
            class V\(index)<T : Any> {
                var stored: T? = null
                var flag = false
                var value: T?
                    get() = stored
                    set(p) = \(body)
            }
            """
        }
        sources.append("""
        fun <T : Any> f(p: T?): Unit = p?.let { println(it) } ?: run { println("null") }
        """)
        _ = try SemaFixture(surface: "expression setter Elvis", includeStdlib: true).make(sources: sources)
    }
}

@Suite
struct ExpressionAnnotationLexicalVisibilityTests {
    @Test
    func localClassCanUseItsLexicalOwnersPrivateAnnotation() throws {
        let source = """
        class Owner {
            @Target(AnnotationTarget.EXPRESSION)
            @Retention(AnnotationRetention.SOURCE)
            private annotation class Tag
            fun make(): Int {
                class Local { fun value(): Int = @Tag 7 }
                return Local().value()
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let context = try makeExpressionAnnotationContext(inputs: [path])
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct ExpressionLabelTests {
    @Test func valueExpressionLabelsCompileWithoutUnresolvedReferences() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun value() = target@ 1
        fun nested() = outer@ inner@ if (condition@ true) 1 else 2
        fun control() = 1
        """, includeStdlib: false)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
