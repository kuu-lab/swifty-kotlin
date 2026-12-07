#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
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

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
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

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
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

        let duplicates = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0001" }
        #expect(duplicates.count == 1, "Identical context parameter types should conflict: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
