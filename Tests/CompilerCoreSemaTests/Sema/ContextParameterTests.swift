import Testing
@testable import CompilerCore

#if canImport(Testing)
import Foundation
@testable import CompilerTestSupport

@Suite
struct ContextFunctionTypeTests {
    @Test func acceptsPlainFunctionValueForContextFunctionParameter() throws {
        let source = """
        fun withContext(f: context(String) () -> String) = f("OK")

        fun callWithContext(f: (String) -> String) = withContext(f)

        fun callWithLambda() = callWithContext { s -> s }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func contextualFunctionConversionMovesLeadingParametersToContexts() throws {
        let types = TypeSystem()
        let source = types.make(.functionType(FunctionType(
            params: [types.stringType, types.intType],
            returnType: types.stringType
        )))
        let target = types.make(.functionType(FunctionType(
            contextReceivers: [types.stringType],
            params: [types.intType],
            returnType: types.anyType
        )))

        let converted = try #require(types.contextualFunctionConversionType(from: source, to: target))
        guard case let .functionType(function) = types.kind(of: converted) else {
            Issue.record("Expected converted context function type")
            return
        }
        #expect(function.contextReceivers == [types.stringType])
        #expect(function.params == [types.intType])
        #expect(function.returnType == types.stringType)
        #expect(types.isSubtype(converted, target))
        // Context receivers fold into the leading parameter list, so the
        // unconverted source already shares the target's `(String, Int)` input
        // shape (kotlinc-verified mutual assignability; KUU-4061, KUU-4098).
        #expect(types.isSubtype(source, target))
    }

    @Test func contextualFunctionConversionRejectsDifferentInputArity() {
        let types = TypeSystem()
        let source = types.make(.functionType(FunctionType(params: [], returnType: types.unitType)))
        let target = types.make(.functionType(FunctionType(
            contextReceivers: [types.stringType],
            params: [],
            returnType: types.unitType
        )))

        #expect(types.contextualFunctionConversionType(from: source, to: target) == nil)
    }

    @Test func rejectsPlainFunctionValueWithIncompatibleContextType() throws {
        let source = """
        fun withContext(f: context(String) () -> String) = f("OK")
        fun invalid(f: (Int) -> String) = withContext(f)
        """
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    // KUU-4098: constraint decomposition must fold context receivers into the
    // leading parameter list the same way `isSubtype` does. Type-variable
    // candidates route through decomposition rather than a plain subtype
    // check, so a `context(C) () -> A` argument mismatched a `C.() -> A`
    // (or `(C) -> A`) parameter before the fold was taught here.
    @Test func contextFunctionArgumentMatchesExtensionReceiverParameterThroughTypeVariables() throws {
        let source = """
        interface Raise<in E>
        fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: Raise<OtherError>.() -> Unit
        ) {
        }
        fun <Error, OtherError> Raise<Error>.forward(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
            this.withError(transform, block)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func contextFunctionArgumentMatchesLeadingParameterThroughTypeVariables() throws {
        let source = """
        interface Raise<in E>
        fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: (Raise<OtherError>) -> Unit
        ) {
        }
        fun <Error, OtherError> Raise<Error>.forward(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
            this.withError(transform, block)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func extensionFunctionArgumentMatchesContextReceiverParameterThroughTypeVariables() throws {
        let source = """
        interface Raise<in E>
        fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
        }
        fun <Error, OtherError> Raise<Error>.forward(
            transform: (OtherError) -> Error,
            block: Raise<OtherError>.() -> Unit
        ) {
            this.withError(transform, block)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func rejectsContextFunctionValueWithIncompatibleArity() throws {
        let source = """
        interface Raise<in E>
        fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: () -> Unit
        ) {
        }
        fun <Error, OtherError> Raise<Error>.forward(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
            this.withError(transform, block)
        }
        """
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func testFunctionSubtypingContextReceiverCountMismatch() {
        let ts = TypeSystem()
        let intType = ts.intType
        let left = ts.make(.functionType(FunctionType(
            contextReceivers: [intType],
            params: [],
            returnType: intType
        )))
        let right = ts.make(.functionType(FunctionType(
            contextReceivers: [intType, intType],
            params: [],
            returnType: intType
        )))

        #expect(!(ts.isSubtype(left, right)))
        #expect(!(ts.isSubtype(right, left)))
    }

    @Test func testFunctionSubtypingContextReceiversAreOrderedAndContravariant() {
        let ts = TypeSystem()
        let intType = ts.intType
        let anyType = ts.anyType
        let left = ts.make(.functionType(FunctionType(
            contextReceivers: [anyType, intType],
            params: [],
            returnType: intType
        )))
        let right = ts.make(.functionType(FunctionType(
            contextReceivers: [intType, intType],
            params: [],
            returnType: intType
        )))
        let reordered = ts.make(.functionType(FunctionType(
            contextReceivers: [intType, anyType],
            params: [],
            returnType: intType
        )))

        #expect(ts.isSubtype(left, right))
        #expect(!(ts.isSubtype(right, left)))
        #expect(!(ts.isSubtype(left, reordered)))
    }

    @Test func testWithNullabilityPreservesContextReceivers() {
        let ts = TypeSystem()
        let intType = ts.intType
        let stringType = ts.stringType
        let fn = ts.make(.functionType(FunctionType(
            contextReceivers: [stringType],
            params: [intType],
            returnType: intType
        )))
        let nullable = ts.withNullability(.nullable, for: fn)

        guard case let .functionType(result) = ts.kind(of: nullable) else {
            Issue.record("Expected function type"); return
        }
        #expect(result.contextReceivers == [stringType])
        #expect(result.params == [intType])
        #expect(result.returnType == intType)
        #expect(result.nullability == .nullable)
    }
}

@Suite
struct ContextParameterDefaultArgumentTests {
    @Test
    func namedContextParameterIsInDefaultValueScope() throws {
        let ctx = try semaContext(
            from: """
        open class C(val value: Int)

        context(ctx: C)
        fun topLevel(value: C = ctx) = value.value

        fun enclosing() {
            context(ctx: C, count: Int)
            fun <T : C> local(value: C = ctx, sample: T) = value.value + sample.value + count
            val transformer: (Int, String) -> String = fun(index, text): String {
                val copied: Int = index
                return text
            }
        }
        """,
            frontendFlags: ["opt-in=kotlin.ExperimentalContextParameters"],
            includeStdlib: false
        )

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let localName = ctx.interner.intern("local")
        let local = try #require(ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = ast.arena.exprs[index],
                  name == localName else { return nil }
            return sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(index)))
        }.first)
        let signature = try #require(sema.symbols.functionSignature(for: local))
        let c = try #require(ctx.symbol("C"))
        let cType = sema.types.make(.classType(ClassType(classSymbol: c)))
        #expect(signature.contextReceiverTypes == [cType, sema.types.intType])
        #expect(signature.contextParameterTypes == [cType, sema.types.intType])
        #expect(signature.contextParameterSymbols.compactMap {
            sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) }
        } == ["ctx", "count"])
        #expect(signature.typeParameterUpperBoundsList == [[cType]])

    }
}

@Suite
struct ContextParameterOverloadTests {
    @Test func leanArgumentMappingReadsBothPairListsInOrder() throws {
        let mixed = try #require(LeanParser.argumentMapping(
            parameterCount: 2, argumentCount: 3, contextNames: [42],
            body: [0, 0, 0, 0, 0, 0, 1, 2, 100, 1, 0, 42, 1, 1, 101]
        ))
        #expect(mixed.status == 2 && mixed.missingPlusOne == 0)
        #expect(mixed.contextArgumentsByIndex == [1: 0])
        #expect(mixed.valueMapping.map { $0.arg } == [0, 2] && mixed.valueMapping.map { $0.param } == [1, 0])
        let context = try #require(LeanParser.argumentMapping(parameterCount: 0, argumentCount: 1, contextNames: [42], contextOnly: true, body: [1, 0, 42]))
        #expect(context.status == 2 && context.contextArgumentsByIndex == [0: 0] && context.valueMapping.isEmpty)
        let missing = try #require(LeanParser.argumentMapping(parameterCount: 1, argumentCount: 0, contextNames: [], body: [0, 0, 0]))
        #expect(missing.status == 1 && missing.missingPlusOne == 1 && missing.contextMapping.isEmpty && missing.valueMapping.isEmpty)
    }

    private func context(_ source: String, emit: EmitMode = .kirDump) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            emit: emit,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func contextAndNonContextMemberOverloadsResolveWithExplicitArgument() throws {
        let ctx = context("""
        class Scope
        class Result
        @OptIn(kotlin.ExperimentalContextParameters::class)
        interface Interface {
            fun foo(): Result
            context(scope: Scope)
            fun foo(): Result
        }
        @OptIn(kotlin.ExperimentalContextParameters::class)
        fun invoke(receiver: Interface, scope: Scope): Result = receiver.foo(scope = scope)
        """, emit: .jvmJar)

        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.prefix(10).map { ($0.code, $0.message) })")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "foo", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.contextParameterTypes.count == 1)
        #expect(binding.contextParameterArgumentMapping == [0: 0])
    }

    @Test
    func nullableOverloadsAreAllowedForNativeEmission() throws {
        let ctx = context("""
        class Value
        fun pick(value: Value) {}
        fun pick(value: Value?) {}
        """, emit: .executable)

        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.prefix(10).map { ($0.code, $0.message) })")
    }

    @Test
    func nullableOverloadsStillReportJVMErasureConflictForJVMEmission() throws {
        let ctx = context("""
        class Value
        fun pick(value: Value) {}
        fun pick(value: Value?) {}
        """, emit: .jvmJar)

        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0001"
                && $0.message == "Duplicate JVM-erased callable declaration in the same package scope."
        })
    }
}

@Suite
struct ContextPropertyRedeclarationTests {
    @Test
    func contextAndOrdinaryPropertiesInOneFileCoexist() throws {
        let source = """
        class A
        context(a: A) val b: Int get() = 1
        val b: Int get() = 2
        fun read(): Int = b
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Context and ordinary properties should coexist: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func contextAndOrdinaryPropertiesCoexistRegardlessOfDeclarationOrder(reverse: Bool) throws {
        let contextSource = """
        package sample
        class A
        context(a: A)
        val b: Int get() = 1
        """
        let ordinarySource = """
        package sample
        val b: Int get() = 2
        fun read(): Int = b
        """
        let sources = reverse ? [ordinarySource, contextSource] : [contextSource, ordinarySource]

        let ctx = try semaContext(from: sources, includeStdlib: false, allowDefaultStdlibLibrary: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Context and ordinary properties should coexist: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contextPropertiesWithDifferentParameterTypesCoexist() throws {
        let source = """
        class A
        class B
        context(a: A) val value: Int get() = 1
        context(b: B) val value: Int get() = 2
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Different context parameter types should distinguish properties: \(errors)")
    }

    @Test
    func contextPropertiesWithIdenticalParameterTypesConflict() throws {
        let source = """
        class A
        context(a: A) val value: Int get() = 1
        context(other: A) val value: Int get() = 2
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)

        let duplicates = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0001")
        #expect(duplicates.count == 1, "Identical context parameter types should conflict: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ContextStdlibHelperOptInTests {
    // KUU-3781: kotlin-stdlib 2.4.20 carries no
    // @ExperimentalContextParameters on the `context`/`contextOf` helper
    // overloads, so calling them must not require @OptIn. The bundled copy
    // still had the marker and reported KSWIFTK-SEMA-OPT-IN on every
    // `context(...) { }` call.
    @Test
    func contextScopeHelpersDoNotRequireOptIn() throws {
        let ctx = try semaContext(
            from: """
        fun useContextHelpers(): String =
            context("one") { contextOf<String>() } +
                context(1, 2) { contextOf<Int>().toString() }
        """,
            includeStdlib: true
        )

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // The marker itself still gates user-declared APIs — matching kotlinc,
    // which keeps @RequiresOptIn on ExperimentalContextParameters.
    @Test
    func userDeclaredContextMarkerStillRequiresOptIn() throws {
        let ctx = try semaContext(
            from: """
        @kotlin.ExperimentalContextParameters
        fun markedApi(): Int = 1

        fun caller(): Int = markedApi()
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-OPT-IN", atLeast: true)],
            includeStdlib: true
        )

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
        }, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif

extension ContextFunctionTypeTests {
    @Test func contextualConversionPartitionsParametersAndPreservesSourceTraits() throws {
        let types = TypeSystem()
        let source = types.make(.functionType(FunctionType(
            params: [types.stringType, types.charType, types.intType, types.longType, types.doubleType],
            returnType: types.stringType,
            isSuspend: true,
            isCallableReference: true,
            nullability: .nullable,
            throws: [types.anyType]
        )))
        let target = types.make(.functionType(FunctionType(
            contextReceivers: [types.anyType, types.anyType],
            receiver: types.anyType,
            params: [types.anyType, types.anyType],
            returnType: types.unitType
        )))
        let expected = FunctionType(
            contextReceivers: [types.stringType, types.charType],
            receiver: types.intType,
            params: [types.longType, types.doubleType],
            returnType: types.stringType,
            isSuspend: true,
            isCallableReference: true,
            nullability: .nullable,
            throws: [types.anyType]
        )

        let converted = try #require(types.contextualFunctionConversionType(from: source, to: target))
        #expect(types.kind(of: converted) == .functionType(expected))
    }

    @Test func contextualConversionComposesWithSuspendConversion() throws {
        let types = TypeSystem()
        let source = types.make(.functionType(FunctionType(
            params: [types.stringType, types.intType],
            returnType: types.unitType,
            throws: [types.anyType]
        )))
        let target = types.make(.functionType(FunctionType(
            contextReceivers: [types.stringType],
            receiver: types.intType,
            params: [],
            returnType: types.unitType,
            isSuspend: true
        )))
        let expected = FunctionType(
            contextReceivers: [types.stringType],
            receiver: types.intType,
            params: [],
            returnType: types.unitType,
            isSuspend: true,
            throws: [types.anyType]
        )

        let converted = try #require(types.functionArgumentConversionType(from: source, to: target))
        #expect(types.kind(of: converted) == .functionType(expected))
    }
}
