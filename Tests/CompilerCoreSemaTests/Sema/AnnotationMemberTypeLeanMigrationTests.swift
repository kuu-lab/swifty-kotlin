@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AnnotationMemberTypeLeanMigrationTests {
    private func makeNoStdlibContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return context
    }

    private func annotationDiagnostics(_ source: String) throws -> [Diagnostic] {
        let context = makeNoStdlibContext(source)
        try runSema(context)
        return context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0411" }
    }

    private func annotationOffset(in source: String) throws -> Int {
        let range = try #require(source.range(of: "annotation class"))
        return source.distance(from: source.startIndex, to: range.lowerBound)
    }

    @Test
    func enumArrayPrimitiveArrayAndNonNullScalarsAreLegal() throws {
        let source = """
        enum class Direction { NORTH }
        annotation class Meta(val value: Int)
        annotation class Valid(
            val primitive: Int,
            val text: String,
            val enumValue: Direction,
            val annotationValue: Meta,
            val reflected: KClass<Direction>,
            val values: Array<Direction>,
            val ints: IntArray
        )
        """
        let context = makeNoStdlibContext("import kotlin.reflect.KClass\n" + source)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0411" }.isEmpty)
    }

    @Test
    func nullableScalarIsRejectedAtAnnotationDeclaration() throws {
        let source = """
annotation class InvalidNullable(val value: String?)
"""
        let diagnostics = try annotationDiagnostics(source)
        #expect(diagnostics.count == 1)
        let expectedOffset = try annotationOffset(in: source)
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset)
    }

    @Test
    func starAndProjectedArrayElementsAreRejectedAtAnnotationDeclaration() throws {
        for type in ["Array<*>", "Array<out Direction>", "Array<in Direction>"] {
            let source = """
enum class Direction { NORTH }
annotation class InvalidProjection(val value: \(type))
"""
            let diagnostics = try annotationDiagnostics(source)
            #expect(diagnostics.count == 1, "\(type): \(diagnostics)")
            let expectedOffset = try annotationOffset(in: source)
            #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset, "\(type)")
        }
    }

    @Test
    func userTypeWithSameShortNameAsKotlinArrayIsRejected() throws {
        let source = """
class Array<T>
enum class Direction { NORTH }
annotation class InvalidSameName(val value: Array<Direction>)
"""
        let diagnostics = try annotationDiagnostics(source)
        #expect(diagnostics.count == 1)
        let expectedOffset = try annotationOffset(in: source)
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset)
    }
}
