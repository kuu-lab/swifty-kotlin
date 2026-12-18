import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstructorInferenceDiagnosticLeanMigrationTests {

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
