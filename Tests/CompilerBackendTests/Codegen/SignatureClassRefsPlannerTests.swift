import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature class references planner")
struct SignatureClassRefsPlannerTests {
    @Test
    func preservesNestedClassReferencesInLongSignatures() {
        let outer = String(repeating: "A", count: 2050)
        let signature = "L\(outer)<LB<TT;>.C;>;"
        #expect(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: signature) == [outer, "B", "B$C"])
    }

    @Test
    func retriesWhenNestedNamesExpandBeyondTheInputCapacity() {
        let outer = String(repeating: "A", count: 100)
        let signature = "L\(outer)<TT;>.C;"
        #expect(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: signature) == [outer, "\(outer)$C"])
    }

    @Test("deeply nested generic signatures fit the planned Lean output capacity")
    func deeplyNestedGenericSignaturesFitCapacity() {
        let signature = "LA<LB<LC<TT;>.D;>.E;>;"
        #expect(LeanSignatureClassRefsPlanner.classReferences(in: signature) != nil)
    }

    @Test("type variable names are never reported as class references")
    func typeVariablesExcluded() {
        let refs = LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: "Ljava/util/List<TT;>;")
        #expect(!refs.contains("T"))
        #expect(refs.contains("java/util/List"))
    }

    @Test("dots in nested names become dollar signs")
    func nestedNamesMapped() {
        let refs = LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: "Lcom/foo/Outer.Inner;")
        #expect(refs.contains("com/foo/Outer$Inner"))
    }
}
