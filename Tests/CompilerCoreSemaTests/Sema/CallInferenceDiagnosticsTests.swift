@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CallInferenceDiagnosticsTests {}

extension CallInferenceDiagnosticsTests {

    @Test
    func semaPreservesLexicalEvidenceAndDiagnosticOrder() throws {
        let source = """
        class Box<T>(val consume: (T) -> Int) {
            fun byExpected(): Box<T> = Box { value -> 1 }
            fun byExplicit() { val box = Box<T> { value -> 2 } }
            fun byAnnotation() { val box = Box { value: T -> 3 } }
            fun byArgument() { val box = Box(consume) }
            fun missing() {
                val first = Box { value -> 4 }
                val second = Box { value -> 5 }
            }
        }
        """
        let message = "Cannot infer type argument from the call arguments and expected type; provide explicit type arguments or an explicit expected type."
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-INFER", containing: message, count: 2)],
            includeStdlib: false
        )
        let offsets = try ["Box { value -> 4 }", "Box { value -> 5 }"].map { call in
            let start = try #require(source.range(of: call)).lowerBound
            return source.utf8.distance(from: source.utf8.startIndex, to: start)
        }
        #expect(ctx.errorDiagnostics.compactMap { $0.primaryRange?.start.offset } == offsets)
    }
}

#if canImport(Testing)
extension CallInferenceDiagnosticsTests {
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
