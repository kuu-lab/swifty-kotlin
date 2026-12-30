@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Kotlin rejects invoking a nullable function value without `?.`/`!!`;
/// a direct call must not lower a null function object into
/// `kk_function_invoke` (KUU-644).
@Suite
struct NullableFunctionValueCallRejectionTests {

    private func compileAndCollectDiagnostics(_ source: String) throws -> DiagnosticEngine {
        var result: DiagnosticEngine?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            result = ctx.diagnostics
        }
        return try requireTestValue(result, "Expected diagnostics after Sema")
    }

    @Test
    func nonSafeInvokeOnNullableFunctionPropertyIsRejected() throws {
        // `h?.f` has type `((Int) -> Int)?`, so the non-safe `.invoke` call
        // is illegal — Kotlin wants `h?.f?.invoke(3)`.
        let diagnostics = try compileAndCollectDiagnostics("""
        class Holder(val f: (Int) -> Int)

        fun main() {
            val h: Holder? = null
            println(h?.f.invoke(3))
        }
        """)

        // A non-safe `x.invoke` on a nullable function value is rejected as
        // an unsafe call on a nullable receiver (KUU-4138), not through the
        // function-value path that emits SEMA-0024.
        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" }
        #expect(found, "Expected SEMA-0026 for non-safe invoke on nullable function value, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func directCallOnNullableFunctionPropertyIsRejected() throws {
        // `f` itself is nullable: `h.f(3)` and `h?.f(3)` are both illegal.
        let diagnostics = try compileAndCollectDiagnostics("""
        class Holder(val f: ((Int) -> Int)?)

        fun main() {
            val h = Holder(null)
            println(h.f(3))
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" }
        #expect(found, "Expected SEMA-0024 for direct call on nullable function property, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func safeCallOnNullableFunctionPropertyIsAccepted() throws {
        // The correct Kotlin spelling must still type-check.
        let diagnostics = try compileAndCollectDiagnostics("""
        class Holder(val f: ((Int) -> Int)?)

        fun main() {
            val h = Holder({ it + 1 })
            println(h.f?.invoke(3))
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" }
        #expect(!found, "Unexpected SEMA-0024 for safe invoke on nullable function property, got: \(diagnostics.diagnostics.map(\.code))")
    }
}

/// Invoking a possibly-null function value without `?.invoke`/`!!` is an
/// unsafe call: `f()` on `f: (() -> Unit)?` is rejected even though the
/// structural function type resolves — the same rejection applies to a
/// type parameter whose bound is a nullable function type (`c(t)` on
/// `c: F` where `F : ((T) -> R)?`) and to explicit `x.invoke(...)` forms
/// (KUU-4138). Safe calls, `!!`, and stable `!= null` narrowings keep
/// working.
@Suite
struct NullableFunctionValueInvocationTests {
    @Test(arguments: [
        // Bare call on a nullable function-typed value.
        "fun bad(f: (() -> Unit)?) = f()",
        "fun bad(f: ((Int) -> Int)?) = f(3)",
        "fun bad() { val f: (() -> Unit)? = null; f() }",
        // Explicit `.invoke` on a nullable function-typed value.
        "fun bad(f: (() -> Unit)?) = f.invoke()",
        // Type parameter bounded by a nullable function type (KUU-4087 made
        // these reach the invoke path; the bound keeps them nullable).
        "fun <T, R, F : ((T) -> R)?> bad(t: T, c: F): R = c(t)",
        "fun <T, R, F : ((T) -> R)?> bad(t: T, c: F): R = c.invoke(t)",
        "fun <T, R, G : ((T) -> R)?, F : G> bad(t: T, c: F): R = c(t)",
        "fun <T, R, F> bad(t: T, c: F): R where F : ((T) -> R)? = c(t)",
        // Nullable function value produced by an indexing expression.
        "fun bad(a: MutableList<(() -> Unit)?>) = a[0]()",
    ])
    func rejectsUnsafeNullableFunctionValueInvocation(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected SEMA-0026 for unsafe nullable invoke: \(source)\n\(ctx.diagnostics.diagnostics)"
        )
    }

    @Test(arguments: [
        // Safe call forms.
        "fun ok(f: (() -> Unit)?) = f?.invoke()",
        "fun <T, R, F : ((T) -> R)?> ok(t: T, c: F): R? = c?.invoke(t)",
        // `!!` assertion.
        "fun ok(f: (() -> Unit)?) = f!!()",
        "fun <T, R, F : ((T) -> R)?> ok(t: T, c: F): R = c!!(t)",
        // Smart casts on stable locals and parameters.
        "fun ok(f: (() -> Unit)?) { if (f != null) f() }",
        "fun ok() { var f: (() -> Unit)? = { }; if (f != null) f() }",
        "fun <T, R, F : ((T) -> R)?> ok(t: T, c: F): R? { if (c != null) return c(t); return null }",
        "fun ok(f: (() -> Unit)?) { if (f != null) f.invoke() }",
        // Non-nullable bound keeps the KUU-4087 invoke path working.
        "fun <T, R, F : (T) -> R> ok(t: T, c: F): R = c(t)",
        "fun <T, R, F : (T) -> R> ok(t: T, c: F): R = c.invoke(t)",
        // Non-nullable function values are unaffected.
        "fun ok(f: () -> Unit) = f()",
        "fun ok(f: () -> Unit) = f.invoke()",
    ])
    func acceptsNullSafeFunctionValueInvocation(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Expected acceptance: \(source)\n\(ctx.diagnostics.diagnostics)")
    }
}

/// Regression coverage for KUU-3477: `equals` requires a safe call on nullable receivers.
@Suite
struct NullableReceiverEqualsTests {
    @Test
    func rejectsBareEqualsOnNullableAny() throws {
        let ctx = try semaContext(from: """
        fun inspect(value: Any?) {
            value.equals(null)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "Expected one nullable-receiver error, got: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0026", "Unexpected diagnostics: \(errors)")
    }

    @Test
    func preservesSafeEqualsAndOtherNullableAnyOperations() throws {
        let ctx = try semaContext(from: """
        fun inspect(nullable: Any?, nonNull: Any) {
            val safeEquals: Boolean? = nullable?.equals(nonNull)
            val safeHashCode: Int? = nullable?.hashCode()
            val nonNullEquals: Boolean = nonNull.equals(nonNull)
            val equalsNull: Boolean = nullable == null
            if (nullable != null) {
                val smartCastEquals: Boolean = nullable.equals(nonNull)
            }
            nullable.toString()
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Expected legal nullable operations to resolve, got: \(ctx.diagnostics.diagnostics)")
    }
}

/// Regression coverage for KUU-751: Kotlin's `Any?.toString()` extension must
/// be callable from nullable receivers, including a null literal.
@Suite
struct NullableReceiverToStringTests {
    @Test
    func nullableStringAndNullLiteralResolveToString() {
        let source = """
        fun main() {
            val s: String? = null
            println(s.toString())
            val s2: String? = "x"
            println(s2.toString())
            println(null.toString())
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        do {
            try runToKIR(ctx)
        } catch {
            // The diagnostics below are the assertion for this regression.
        }

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Nullable String and null-literal toString() should resolve, got: \(errors)"
        )
    }
}

struct NullableStringCompoundAssignTests {
    @Test(arguments: ["local", "member", "indexed"], ["String?", "Any?"])
    func onlyNullableStringAcceptsArbitraryConcatenation(context: String, elementType: String) throws {
        let operation = switch context {
        case "member": "holder.value += 42"
        case "indexed": "slots[0] += 42"
        default: "var value: \(elementType) = null; value += 42; val normalized: String = value"
        }
        let ctx = try semaContext(
            from: """
        class Holder(var value: \(elementType))
        class Slots {
            operator fun get(index: Int): \(elementType) = null
            operator fun set(index: Int, value: \(elementType)) {}
        }
        fun test(holder: Holder, slots: Slots) { \(operation) }
        """,
            expecting: elementType == "String?" ? [] : [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError == (elementType != "String?"), "\(ctx.diagnostics.diagnostics)")
        if elementType != "String?" {
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
        }
    }

    @Test(arguments: ["String", "String?"])
    func resolvedConcatenationUsesItsDeclaredResultType(resultType: String) throws {
        let result = resultType == "String" ? "\"joined\"" : "null"
        try withTemporaryFile(contents: """
        operator fun String?.plus(other: Int): \(resultType) = \(result)
        fun test() {
            var value: String? = null
            value += 42
            val normalized: String = value
        }
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == (resultType == "String?"), "\(ctx.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct NullableUnsafeArithmeticTests {
    @Test
    func rejectsNullableReceiverArithmeticBinaryOperators() throws {
        let operators = ["+", "-", "*", "/", "%"]
        for op in operators {
            let ctx = try semaContext(from: """
            fun test(x: Int?, y: Int) {
                val r = x \(op) y
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
            #expect(
                ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
                "Expected KSWIFTK-SEMA-0026 for operator '\(op)', got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test
    func rejectsNullableOperandForBuiltinArithmetic() throws {
        let ctx = try semaContext(from: """
        fun test(x: Int, y: Int?) {
            val r = x + y
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" },
            "Expected KSWIFTK-SEMA-0002 for nullable rhs, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func rejectsNullableReceiverComparisonAndRangeOperators() throws {
        let operators = ["<", "<=", ">", ">=", "..", "..<"]
        for op in operators {
            let ctx = try semaContext(from: """
            fun test(x: Int?, y: Int) {
                val r = x \(op) y
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
            #expect(
                ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
                "Expected KSWIFTK-SEMA-0026 for operator '\(op)', got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test
    func rejectsNullableReceiverUnaryArithmeticOperators() throws {
        let operators = ["+", "-"]
        for op in operators {
            let ctx = try semaContext(from: """
            fun test(x: Int?) {
                val r = \(op)x
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
            #expect(
                ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
                "Expected KSWIFTK-SEMA-0026 for unary '\(op)', got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test
    func preservesUnaryFailureDiagnosticsAndErrorBindingsWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        class Missing
        class Present { operator fun unaryPlus(): Int = 1 }
        fun missingNullable(x: Missing?) { val result = +x }
        fun presentNullable(x: Present?) { val result = +x }
        fun boolean(x: Boolean) { val result = -x }
        fun character(x: Char) { val result = +x }
        fun missing(x: Missing) { val result = -x }
        """, expecting: [
            .error("KSWIFTK-SEMA-0026", containing: "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.", count: 2),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload found for operator 'unaryMinus'.", count: 2),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload found for operator 'unaryPlus'.", count: 1),
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let unaryIDs = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case .unaryExpr = ast.arena.expr(id) else { return nil }
            return id
        }
        #expect(unaryIDs.count == 5)
        for id in unaryIDs {
            #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
        }
        #expect(ctx.errorDiagnostics.count == 5)
    }

    @Test
    func acceptsNullableReceiverWhenOperatorExtensionExists() throws {
        let ctx = try semaContext(from: """
        operator fun Int?.plus(y: Int): Int = (this ?: 0) + y
        fun test(x: Int?) {
            val r = x + 1
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func acceptsNullableStringPlus() throws {
        let ctx = try semaContext(from: """
        fun test(s: String?) {
            val r = s + 1
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func acceptsNonNullPrimitiveArithmetic() throws {
        let ctx = try semaContext(from: """
        fun test(x: Int, y: Int) {
            val r = x + y
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct NullableLocalIncrementAssignmentTypeTests {
    @Test
    func nullablePrimitiveIncExtensionCanCallPrimitiveIncAfterNullCheck() throws {
        let ctx = try semaContext(from: """
        operator fun Int?.inc(): Int {
            if (this != null) return this.inc()
            throw NullPointerException()
        }
        fun incrementNullable() {
            var value: Int? = 10
            value++
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableIncAndDecResultsFitDeclaredNullableLocalType() throws {
        let ctx = try semaContext(from: """
        class C
        operator fun C?.inc(): C? = null
        operator fun C?.dec(): C? = null
        fun validInc() {
            var value: C?
            value = C()
            ++value
        }
        fun validDec() {
            var value: C?
            value = C()
            --value
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableIncAndDecResultsDoNotFitDeclaredNonNullableLocalType() throws {
        let ctx = try semaContext(from: """
        class C
        operator fun C?.inc(): C? = null
        operator fun C?.dec(): C? = null
        fun invalidInc() {
            var value: C = C()
            ++value
        }
        fun invalidDec() {
            var value: C = C()
            --value
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0303", atLeast: true)], includeStdlib: false)

        let incrementAssignmentErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0303")
        #expect(incrementAssignmentErrors.count == 2, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct NullableUnitTests {
    @Test
    func typeSystemPreservesNullableUnit() {
        let types = TypeSystem()
        let nullable = types.makeNullable(types.unitType)
        #expect(nullable != types.unitType)
        #expect(types.kind(of: nullable) == .nullableUnit)
        #expect(types.nullability(of: nullable) == .nullable)
        #expect(!types.isDefinitelyNonNull(nullable))
        #expect(types.makeNonNullable(nullable) == types.unitType)
        #expect(types.makeNullable(nullable) == nullable)
        #expect(types.isSubtype(types.nullableNothingType, nullable))
        #expect(types.isSubtype(types.unitType, nullable))
        #expect(!types.isSubtype(nullable, types.unitType))
        #expect(!types.isSubtype(nullable, types.anyType))
        #expect(types.isSubtype(nullable, types.nullableAnyType))
        #expect(types.lub([types.unitType, types.nullableNothingType]) == nullable)
        #expect(types.lub([types.unitType, nullable]) == nullable)
        #expect(types.renderType(nullable) == "Unit?")
        let symbol = SymbolID(rawValue: 42)
        types.unitClassSymbol = symbol
        let nominal = types.make(.classType(ClassType(classSymbol: symbol)))
        let nullableNominal = types.makeNullable(nominal)
        #expect(types.isSubtype(nominal, types.unitType))
        #expect(types.isSubtype(types.unitType, nullableNominal))
        #expect(types.isSubtype(nullableNominal, nullable))
        #expect(types.isSubtype(nullable, nullableNominal))
        #expect(!types.isSubtype(nullableNominal, types.unitType))
    }

    @Test
    func nullableUnitMetadataRoundTrips() throws {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let encoded = NameMangler().encodeType(
            types.makeNullable(types.unitType), symbols: symbols, types: types, nameResolver: nil
        )
        #expect(encoded == "Q<U>")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "NullableUnit", "metadata": "metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(
            kind: .function, mangledName: "_", fqName: "nullableunit.empty",
            typeSignature: "F0<\(encoded)>", externalLinkName: "nullable_unit_empty"
        )
        try MetadataEncoder().serializeCompactIndexed([record])
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], emit: .kirDump, searchPaths: [directory.path], includeStdlib: true)
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types, diagnostics: diagnostics,
                interner: interner, importedInlineFunctions: ImportedInlineFunctionStore()
            )
            let function = try #require(symbols.lookup(fqName: ["nullableunit", "empty"].map(interner.intern)))
            #expect(symbols.functionSignature(for: function)?.returnType == types.makeNullable(types.unitType))
            #expect(!diagnostics.hasError)
        }
    }

    @Test
    func nullableUnitInitializersAndReturnsAreAccepted() throws {
        let ctx = try semaContext(from: """
        fun empty(): Unit? = null
        fun present(): Unit? = Unit
        fun main() {
            var unit: Unit? = null
            unit = Unit
            unit = empty()
            val widened: Any? = unit
            val text: String? = unit?.toString()
            val value: Unit = unit ?: Unit
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableUnitExpectActualSignaturesMatch() throws {
        let ctx = try semaContext(from: [
            "expect fun empty(): Unit?",
            "actual fun empty(): Unit? = null"
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { val unit: Unit = null }",
        "fun main() { val nullable: Unit? = null; val unit: Unit = nullable }",
        "fun main() { val unit: Unit? = 1 }",
        "lateinit var unit: Unit?"
    ])
    func invalidUnitInitializersAreRejected(source: String) {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}
