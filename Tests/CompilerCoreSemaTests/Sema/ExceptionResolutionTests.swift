@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

private nonisolated(unsafe) var _catchTypeResolutionCtx: (ctx: CompilationContext, paths: [String])?

private let qualifiedCatchTypeNames = [
    "kotlin.IllegalStateException",
    "kotlin.UninitializedPropertyAccessException",
    "kotlin.RuntimeException",
    "kotlin.Throwable",
    "java.lang.Exception",
    "java.lang.RuntimeException",
    "java.io.IOException",
    "kotlinx.io.EOFException",
]

private func sharedCatchTypeResolutionCtx() throws -> (ctx: CompilationContext, paths: [String]) {
    if let cached = _catchTypeResolutionCtx { return cached }
    let sources: [String] = [
        """
            package catchres0
            import kotlinx.io.IOException

            fun catchImported(): String {
                return try {
                    "try"
                } catch (e: IOException) {
                    "catch"
                }
            }
        """,
        """
            package catchres1
            import kotlinx.io.*

            fun catchWildcardImported(): String {
                return try {
                    "try"
                } catch (e: IOException) {
                    "catch"
                }
            }
        """,
        """
            package catchres2
            import kotlinx.io.IOException as KxIOException

            fun catchAliased(): String {
                return try {
                    "try"
                } catch (e: KxIOException) {
                    "catch"
                }
            }
        """,
        """
            package catchres3

            fun catchQualified(): String {
                return try {
                    "try"
                } catch (e: kotlinx.io.IOException) {
                    "catch"
                }
            }
        """,
        """
            package catchres4
            import java.io.IOException

            fun catchJavaImported(): String {
                return try {
                    "try"
                } catch (e: IOException) {
                    "catch"
                }
            }
        """,
    ] + qualifiedCatchTypeNames.enumerated().map { index, typeName in
        """
            package catchqualified\(index)

            fun catchQualified(): String {
                return try {
                    "try"
                } catch (e: \(typeName)) {
                    "catch"
                }
            }
        """
    }
    var result: (ctx: CompilationContext, paths: [String])?
    try withTemporaryFiles(contents: sources) { paths in
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
        try runSema(ctx)
        result = (ctx, paths)
    }
    let pair = try #require(result)
    _catchTypeResolutionCtx = pair
    return pair
}

@Suite
struct ThrowOperandResolutionTests {
    @Test(arguments: [
        "fun <T : Throwable> probe(x: T?): Nothing = throw x",
        "fun probe(x: Throwable?): Nothing = throw x",
        "fun <T : Throwable?> probe(x: T): Nothing = throw x",
        "fun <T> probe(x: T): Nothing = throw x",
    ])
    func nullableAndUnboundedThrowableOperandsAreRejected(source: String) throws {
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0414")],
            includeStdlib: false
        )
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0414"])
    }

    @Test
    func nonNullGenericAndSmartCastThrowableOperandsRemainValid() throws {
        let ctx = try semaContext(from: """
        fun <T : Throwable> probe(x: T): Nothing = throw x
        fun <T : Throwable> guarded(x: T?, fallback: Throwable): Nothing =
            if (x != null) throw x else throw fallback
        fun <T : Throwable> asserted(x: T?): Nothing = throw x!!
        fun direct(x: Throwable): Nothing = throw x
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thrown = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case .throwExpr = ast.arena.exprs[index] else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(thrown.count == 5)
        #expect(thrown.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.nothingType })
    }
}

@Suite(.serialized)
struct CatchClauseTypeResolutionTests {
    private func catchParamClassSymbol(
        in ctx: CompilationContext,
        path: String
    ) throws -> SymbolID {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tryExprID = try #require(firstExprID(in: ast, path: path, ctx: ctx) { _, expr in
            if case .tryExpr = expr {
                return true
            }
            return false
        })
        guard case let .tryExpr(_, catchClauses, _, _)? = ast.arena.expr(tryExprID),
              let clause = catchClauses.first
        else {
            Issue.record("Expected try expression with a catch clause")
            return .invalid
        }
        let binding = try #require(sema.bindings.catchClauseBinding(for: clause.body))
        guard case let .classType(classType) = sema.types.kind(of: binding.parameterType) else {
            Issue.record("Expected class catch parameter type")
            return .invalid
        }
        return classType.classSymbol
    }

    private func requireClassSymbol(
        _ fqName: [String],
        in ctx: CompilationContext
    ) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        return try #require(
            sema.symbols.lookup(fqName: fqName.map { ctx.interner.intern($0) }),
            "Expected bundled class \(fqName.joined(separator: ".")) to exist"
        )
    }

    @Test func testCatchTypeFollowsExplicitImport() throws {
        let (ctx, paths) = try sharedCatchTypeResolutionCtx()
        #expect(
            try catchParamClassSymbol(in: ctx, path: paths[0]) ==
                requireClassSymbol(["kotlinx", "io", "IOException"], in: ctx)
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsForPath(paths[0], in: ctx))
    }

    @Test func testCatchTypeFollowsWildcardImport() throws {
        let (ctx, paths) = try sharedCatchTypeResolutionCtx()
        #expect(
            try catchParamClassSymbol(in: ctx, path: paths[1]) ==
                requireClassSymbol(["kotlinx", "io", "IOException"], in: ctx)
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsForPath(paths[1], in: ctx))
    }

    @Test func testCatchTypeFollowsImportAlias() throws {
        let (ctx, paths) = try sharedCatchTypeResolutionCtx()
        #expect(
            try catchParamClassSymbol(in: ctx, path: paths[2]) ==
                requireClassSymbol(["kotlinx", "io", "IOException"], in: ctx)
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsForPath(paths[2], in: ctx))
    }

    @Test func testCatchTypeResolvesQualifiedName() throws {
        let (ctx, paths) = try sharedCatchTypeResolutionCtx()
        #expect(
            try catchParamClassSymbol(in: ctx, path: paths[3]) ==
                requireClassSymbol(["kotlinx", "io", "IOException"], in: ctx)
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsForPath(paths[3], in: ctx))
    }

    @Test func testCatchTypeFollowsJavaIoImport() throws {
        let (ctx, paths) = try sharedCatchTypeResolutionCtx()
        #expect(
            try catchParamClassSymbol(in: ctx, path: paths[4]) ==
                requireClassSymbol(["kotlinx", "io", "IOException"], in: ctx)
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsForPath(paths[4], in: ctx))
    }

    @Test func testUnqualifiedNoClassDefFoundErrorCatchResolvesToKotlinError() throws {
        try withTemporaryFiles(contents: [
            """
                fun probe(block: () -> Unit) {
                    try { block() } catch (_: NoClassDefFoundError) {}
                }
            """,
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            #expect(
                try catchParamClassSymbol(in: ctx, path: paths[0]) ==
                    requireClassSymbol(["kotlin", "Error"], in: ctx)
            )
            assertNoDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsForPath(paths[0], in: ctx))
        }
    }

    @Test(arguments: qualifiedCatchTypeNames.indices)
    func testPackageQualifiedCatchTypePreservesPathAndClassSymbol(index: Int) throws {
        let (ctx, paths) = try sharedCatchTypeResolutionCtx()
        let path = paths[5 + index]
        let typeName = qualifiedCatchTypeNames[index]
        let expectedPath = typeName.split(separator: ".").map(String.init)
        let ast = try #require(ctx.ast)
        let tryExprID = try #require(firstExprID(in: ast, path: path, ctx: ctx) { _, expr in
            if case .tryExpr = expr { return true }
            return false
        })
        guard case let .tryExpr(_, clauses, _, _)? = ast.arena.expr(tryExprID),
              let typeRef = clauses.first?.paramType,
              case let .named(parsedPath, _, _)? = ast.arena.typeRef(typeRef)
        else {
            Issue.record("Expected named catch parameter type for \(typeName)")
            return
        }
        #expect(parsedPath.map { ctx.interner.resolve($0) } == expectedPath)
        let expectedClassPath: [String]
        switch typeName {
        case "java.io.IOException":
            expectedClassPath = ["kotlinx", "io", "IOException"]
        case "java.lang.Exception":
            expectedClassPath = ["kotlin", "Exception"]
        case "java.lang.RuntimeException":
            expectedClassPath = ["kotlin", "RuntimeException"]
        default:
            expectedClassPath = expectedPath
        }
        #expect(try catchParamClassSymbol(in: ctx, path: path) == requireClassSymbol(expectedClassPath, in: ctx))
        #expect(diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }.isEmpty)
    }

    @Test(arguments: [
        "NonExistentException",
        "kotlin.NonExistentException",
        "missing.IllegalStateException",
        "missing.Exception",
        "missing.RuntimeException",
        "missing.io.IOException",
    ])
    func testUnresolvedCatchTypeStillEmitsSema0085(typeName: String) throws {
        var diagnosticsByPath: [Diagnostic] = []
        try withTemporaryFiles(contents: [
            """
                package catchresbad
                fun f(): String {
                    return try {
                        "try"
                    } catch (e: \(typeName)) {
                        "catch"
                    }
                }
            """,
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            diagnosticsByPath = diagnosticsForPath(paths[0], in: ctx)
        }
        assertHasDiagnostic("KSWIFTK-SEMA-0085", in: diagnosticsByPath)
        #expect(diagnosticsByPath.contains {
            $0.code == "KSWIFTK-SEMA-0085"
                && $0.message == "Unresolved exception type '\(typeName)' in catch clause."
        })
    }
}

@Suite
struct KotlinExceptionVisibilityTests {
    private func context(_ source: String, useArtifact: Bool) throws -> CompilationContext {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = makeContextFromSource(
            source,
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        if useArtifact {
            _ = try #require(ctx.options.stdlibLibraryPath, "Expected the prebuilt stdlib artifact")
        }
        try runSema(ctx)
        return ctx
    }

    @Test
    func deprecatedNullPointerAliasRemainsUsable() throws {
        let ctx = try context("fun probe(): NullPointerException = KotlinNullPointerException()", useArtifact: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun probe() { KotlinNothingValueException() }",
        "fun probe(value: KotlinNothingValueException) {}",
    ])
    func nothingValueExceptionIsInternal(source: String) throws {
        let ctx = try context(source, useArtifact: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044"
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func suppressedInternalAccessRemainsAvailable() throws {
        let ctx = try context("""
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        fun probe(): Throwable = KotlinNothingValueException("message")
        """, useArtifact: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

struct KotlinTestAnnotationTests {
    @Test(arguments: [
        "@kotlin.test.Test class Invalid",
        "@kotlin.test.BeforeTest class Invalid",
        "@kotlin.test.AfterTest class Invalid",
        "@kotlin.test.Ignore val invalid = 1",
    ])
    func rejectsInvalidAnnotationTarget(source: String) {
        let ctx = makeContext(source, useArtifact: true)
        do {
            try runSema(ctx)
        } catch {
            // Invalid targets are expected to stop the Sema phase.
        }
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-ANNOTATION-TARGET")
    }

    @Test
    func experimentalApiRequiresOptIn() {
        let ctx = makeContext("""
        @kotlin.test.ExperimentalKotlinTestApi
        fun experimental() = 1
        fun caller() = experimental()
        """, useArtifact: true)
        do {
            try runSema(ctx)
        } catch {
            // The call without opt-in is expected to stop the Sema phase.
        }
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-OPT-IN")
    }

    private func makeContext(_ source: String, useArtifact: Bool) -> CompilationContext {
        if useArtifact {
            TestStdlibCache.shared.prepare()
        }
        return makeContextFromSource(
            source,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
    }
}

@Suite
struct NegativeArraySizeExceptionConstructorSourceTests {
    enum Mode: CaseIterable {
        case bare, source, artifact
    }

    @Test(arguments: Mode.allCases)
    func constructorsHaveOneOwnerAndRetainTheirPublicShape(mode: Mode) throws {
        if mode == .artifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
            fun empty(): NegativeArraySizeException = NegativeArraySizeException()
            fun text(): NegativeArraySizeException = NegativeArraySizeException("message")
            fun nullable(): NegativeArraySizeException = NegativeArraySizeException(null)
            """,
            emit: mode == .artifact ? .executable : .kirDump,
            includeStdlib: mode != .bare,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("kotlin.NegativeArraySizeException"))
        let base = try #require(ctx.symbol("kotlin.RuntimeException"))
        #expect(sema.symbols.symbol(owner)?.flags.contains(.openType) == true)
        #expect(sema.symbols.directSupertypes(for: owner).contains(base))
        let constructors = sema.symbols.lookupAll(
            fqName: ["kotlin", "NegativeArraySizeException", "<init>"].map(ctx.interner.intern)
        ).filter { sema.symbols.symbol($0)?.kind == .constructor }
        #expect(constructors.count == 2)
        var parameterShapes: Set<[TypeID]> = []
        for constructor in constructors {
            let signature = try #require(sema.symbols.functionSignature(for: constructor))
            parameterShapes.insert(signature.parameterTypes)
            #expect(sema.symbols.parentSymbol(for: constructor) == owner)
            #expect(sema.symbols.symbol(constructor)?.visibility == .public)
            #expect(sema.symbols.isSyntheticStubSymbol(constructor) == (mode == .bare))
            if mode == .source {
                #expect(sema.symbols.isSourceBackedSymbol(constructor))
            } else if mode == .artifact {
                #expect(sema.symbols.isImportedStdlibSymbol(constructor))
            }
        }
        #expect(parameterShapes == [[], [sema.types.makeNullable(sema.types.stringType)]])
        let selected = sema.bindings.callBindings.filter { isUserSourceExpr($0.key, in: ctx) }
            .map { $0.value.chosenCallee }
        #expect(selected.count == 3)
        #expect(Set(selected) == Set(constructors))
    }
}
