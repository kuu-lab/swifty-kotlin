#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ReifiedCallArgumentsLeanMigrationTests {
    @Test
    func reportsInferredIntersectionsInParameterOrderAtTheCall() throws {
        let call = "combine(First(), Second(), First(), Second(), First(), Second())"
        let source = """
        interface Marker
        interface Render
        class First : Marker, Render
        class Second : Marker, Render

        inline fun <reified Zulu, Middle, reified Alpha> combine(
            z1: Zulu, z2: Zulu, m1: Middle, m2: Middle, a1: Alpha, a2: Alpha
        ) {}
        fun <T> arrayOf(first: T, second: T) {}

        fun calls() {
            \(call)
            combine<Any, Any, Any>(First(), Second(), First(), Second(), First(), Second())
            arrayOf(First(), Second())
        }
        """
        let code = "KSWIFTK-SEMA-REIFIED"
        let context = try semaContext(from: source, expecting: [
            .error(code, containing: "reified type parameter 'Zulu'"),
            .error(code, containing: "reified type parameter 'Alpha'"),
        ], includeStdlib: false)

        let callInSource = try #require(source.range(of: call))
        let start = source[..<callInSource.lowerBound].utf8.count
        let end = source[..<callInSource.upperBound].utf8.count
        let diagnostics = context.errorDiagnostics
        #expect(diagnostics.map { $0.message.contains("reified type parameter 'Zulu'") } == [true, false])
        for diagnostic in diagnostics {
            let range = try #require(diagnostic.primaryRange)
            #expect(range.start.offset == start)
            #expect(range.end.offset == end)
        }
    }

    @Test(arguments: [
        ("*", "CapturedType(*)"),
        ("out Number", "CapturedType(out Number)"),
        ("in Int", "CapturedType(in Int)"),
    ])
    func projectedReceiverUsesCaptureDiagnostic(projection: String, capture: String) throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KClass

        inline fun <reified T : Any> KClass<T>.reifiedRead(): Boolean = true
        fun call(receiver: KClass<\(projection)>): Boolean = receiver.reifiedRead()
        """, expecting: [
            .error("KSWIFTK-SEMA-REIFIED", containing: "Cannot use '\(capture)' as reified type parameter."),
        ], includeStdlib: false)
    }
}
#endif
