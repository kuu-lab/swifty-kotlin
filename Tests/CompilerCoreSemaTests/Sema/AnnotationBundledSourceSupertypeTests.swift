@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct AnnotationBundledSourceSupertypeTests {

    @Test
    func testBundledAnnotationKeepsAnyDirectSupertype() throws {
        let source = """
        annotation class Marker
        """

        let ctx = try semaContext(from: source)

        let sema = try #require(ctx.sema)
        let annotationSym = try #require(ctx.symbol("kotlin.Annotation"))

        let anySym = try #require(ctx.symbol("kotlin.Any"))

        let directSupertypes = sema.symbols.directSupertypes(for: annotationSym)
        #expect(
            directSupertypes.contains(anySym),
            "kotlin.Annotation should list kotlin.Any as a direct supertype, got: \(directSupertypes)"
        )

        #expect(
            sema.types.isNominalSubtypeSymbol(annotationSym, of: anySym),
            "kotlin.Annotation should be a nominal subtype of kotlin.Any"
        )
    }

    @Test
    func testAnyMemberCallsOnAnnotationReceiverResolve() throws {
        let source = """
        annotation class Marker

        fun annotationToString(a: Annotation): String = a.toString()
        fun annotationHashCode(a: Annotation): Int = a.hashCode()
        fun annotationEquals(a: Annotation, b: Annotation?): Boolean = a.equals(b)
        """

        let ctx = try semaContext(from: source)

        let userDiagnostics = ctx.diagnostics.diagnostics.filter { diagnostic in
            guard let file = diagnostic.primaryRange?.start.file else { return true }
            return !ctx.sourceManager.path(of: file).hasPrefix("__bundled_")
        }
        #expect(!ctx.diagnostics.hasError)
        #expect(
            userDiagnostics.isEmpty,
            "Expected Any member calls on an Annotation receiver to resolve, got: \(userDiagnostics)"
        )
    }
}
