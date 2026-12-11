#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ExpectActualTypeShapeLeanMigrationTests {
    @Test func matchesNestedExpectActualFunctionAndClassTypes() throws {
        let ctx = makeContextFromSources([
            """
            package sample.kmp
            import kotlin.reflect.KClass

            interface Marker

            expect class Composite<T : Marker> {
                fun apply(
                    handler: context(Marker) suspend T?.(List<out T?>) -> T?,
                    type: KClass<T>
                ): KClass<T>
            }
            """,
            """
            package sample.kmp
            import kotlin.reflect.KClass

            actual class Composite<U : Marker> {
                actual fun apply(
                    handler: context(Marker) suspend U?.(List<out U?>) -> U?,
                    type: KClass<U>
                ): KClass<U> = type
            }
            """,
        ], includeStdlib: true)

        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics for matching nested types: \(errors)")
        let sema = try #require(ctx.sema)
        let owner = ["sample", "kmp", "Composite"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: owner).compactMap { sema.symbols.symbol($0) }
        let expectSymbol = try #require(declarations.first { $0.flags.contains(.expectDeclaration) })
        let actualSymbol = try #require(declarations.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expectSymbol.id) == actualSymbol.id)
    }

    @Test func rejectsExpectActualFunctionTypesWithDifferentSuspendShape() throws {
        let ctx = makeContextFromSources([
            """
            package sample.kmp
            expect class Platform {
                fun accept(block: suspend () -> Unit)
            }
            """,
            """
            package sample.kmp
            actual class Platform {
                actual fun accept(block: () -> Unit) {}
            }
            """,
        ], includeStdlib: true)

        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.contains { $0.code == "KSWIFTK-MPP-UNRESOLVED" }, "Expected a type-shape mismatch: \(errors)")
    }
}
#endif
