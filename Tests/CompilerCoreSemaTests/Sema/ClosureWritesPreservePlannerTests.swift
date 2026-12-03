import Testing
@testable import CompilerCore

@Suite("Closure writes preserve planner")
struct ClosureWritesPreservePlannerTests {
    private typealias Evidence = LeanClosureWritesPreservePlanner.WriteEvidenceInput

    private func evidence(deferred: Bool, hasValue: Bool, capturesEmpty: Bool, typeOk: Bool, subtypeOk: Bool) -> Evidence {
        Evidence(deferred: deferred, hasValue: hasValue, capturesEmpty: capturesEmpty, typeOk: typeOk, subtypeOk: subtypeOk)
    }

    @Test("Authoritative decision matches fallback across write combinations")
    func parityWithFallback() {
        var cases: [[Evidence]] = [[]]
        for deferred in [false, true] {
            for hasValue in [false, true] {
                for subtypeOk in [false, true] {
                    cases.append([evidence(deferred: deferred, hasValue: hasValue, capturesEmpty: true, typeOk: true, subtypeOk: subtypeOk)])
                }
            }
        }
        cases.append([
            evidence(deferred: false, hasValue: false, capturesEmpty: false, typeOk: false, subtypeOk: false),
            evidence(deferred: true, hasValue: true, capturesEmpty: true, typeOk: true, subtypeOk: true),
        ])
        cases.append([
            evidence(deferred: true, hasValue: true, capturesEmpty: true, typeOk: true, subtypeOk: true),
            evidence(deferred: true, hasValue: false, capturesEmpty: true, typeOk: true, subtypeOk: true),
        ])
        for writes in cases {
            let lean = LeanClosureWritesPreservePlanner.preserve(writes: writes)
            let legacy = LeanClosureWritesPreservePlanner.fallback(writes: writes)
            #expect(lean == legacy, "\(writes.count) writes")
        }
    }

    @Test("Non-deferred writes never break preservation; a single failing deferred write does")
    func structuralProperties() {
        #expect(LeanClosureWritesPreservePlanner.preserve(writes: [
            evidence(deferred: false, hasValue: false, capturesEmpty: false, typeOk: false, subtypeOk: false),
        ]))
        #expect(!LeanClosureWritesPreservePlanner.preserve(writes: [
            evidence(deferred: true, hasValue: true, capturesEmpty: true, typeOk: true, subtypeOk: false),
        ]))
        #expect(LeanClosureWritesPreservePlanner.preserve(writes: [
            evidence(deferred: true, hasValue: true, capturesEmpty: true, typeOk: true, subtypeOk: true),
        ]))
        #expect(LeanClosureWritesPreservePlanner.preserve(writes: []))
    }
}

private extension LeanClosureWritesPreservePlanner {
    static func fallback(writes: [WriteEvidenceInput]) -> Bool {
        writes.allSatisfy(writePreserves)
    }

    static func writePreserves(_ write: WriteEvidenceInput) -> Bool {
        guard write.deferred else { return true }
        return write.hasValue && write.capturesEmpty && write.typeOk && write.subtypeOk
    }
}
