@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstructorInferenceDiagnosticLeanMigrationTests {
    @Test
    func matchesSwiftDecisionForEveryCombinationOfFactsAndEvidence() {
        for bits in 0 ..< 128 {
            let isSelf = bits & 1 != 0
            let captured = bits & 2 != 0
            let builder = bits & 4 != 0
            let lexical = bits & 8 != 0
            let expected = bits & 16 != 0
            let explicit = bits & 32 != 0
            let argument = bits & 64 != 0
            var evidenceReads: [Int] = []
            let result = LeanParser.firstConstructorInferenceDiagnostic(
                count: 1,
                facts: { _ in
                    .init(selfSubstitution: isSelf, capturedEnclosing: captured,
                          activeBuilderInference: builder, lexical: lexical)
                },
                evidence: { index in
                    evidenceReads.append(index)
                    return .init(expectedType: expected, explicitType: explicit, argument: argument)
                }
            )
            let needsEvidence = isSelf && !captured && !builder && lexical
            let rejected = isSelf && !captured && !builder && !(lexical && (expected || explicit || argument))
            if rejected {
                guard case .parameter(0) = result else {
                    Issue.record("Expected a diagnostic for facts and evidence \(bits)")
                    continue
                }
            } else {
                guard case .none = result else {
                    Issue.record("Expected acceptance for facts and evidence \(bits)")
                    continue
                }
            }
            #expect(evidenceReads == (needsEvidence ? [0] : []))
        }
    }

    @Test
    func scansParametersInOrderAndStopsOnTheFirstDiagnostic() {
        let parameters: [LeanParser.ConstructorParameterFacts] = [
            .init(selfSubstitution: false, capturedEnclosing: false, activeBuilderInference: false, lexical: false),
            .init(selfSubstitution: true, capturedEnclosing: true, activeBuilderInference: false, lexical: true),
            .init(selfSubstitution: true, capturedEnclosing: false, activeBuilderInference: true, lexical: true),
            .init(selfSubstitution: true, capturedEnclosing: false, activeBuilderInference: false, lexical: true),
            .init(selfSubstitution: true, capturedEnclosing: false, activeBuilderInference: false, lexical: true),
            .init(selfSubstitution: true, capturedEnclosing: false, activeBuilderInference: false, lexical: false),
        ]
        var reads: [String] = []
        let result = LeanParser.firstConstructorInferenceDiagnostic(
            count: parameters.count,
            facts: { index in
                reads.append("facts \(index)")
                return parameters[index]
            },
            evidence: { index in
                reads.append("evidence \(index)")
                return .init(expectedType: index == 3, explicitType: false, argument: false)
            }
        )
        guard case .parameter(4) = result else {
            Issue.record("Expected the first rejected class parameter at index 4")
            return
        }
        #expect(reads == ["facts 0", "facts 1", "facts 2", "facts 3", "evidence 3", "facts 4", "evidence 4"])
    }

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
