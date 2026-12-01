import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature class references planner")
struct SignatureClassRefsPlannerTests {
    @Test("lean and fallback agree across realistic signatures")
    func parityOnRealisticSignatures() {
        let inputs = [
            "Ljava/lang/String;",
            "[[Ljava/util/List<Ljava/lang/String;>;",
            "Ljava/util/Map<Ljava/lang/String;Ljava/lang/Integer;>;",
            "[TT;",
            "TT;",
            "Ljava/util/Map$Entry;",
            "+Ljava/lang/Number;",
            "-Ljava/lang/Number;",
            "[I",
            "Ljava/util/List<+Ljava/lang/Number;>;",
            "Ljava/util/List<-Ljava/lang/Number;>;",
            "Ljava/util/List<*>;",
            "Ljava/util/List<TT;>;",
            "Ljava/util/HashMap<Ljava/lang/String;[Ljava/lang/Object;>;",
            "I",
            "Z",
            "[[I",
            "Lcom/example/Outer$Inner;",
            "Ljava/lang/String;Ljava/lang/Integer;",
            "Ljava/util/List<Ljava/util/List<Ljava/lang/String;>;>;",
            "Lcom/foo/Outer<Ljava/lang/String;>.Thing<Lcom/foo/Container.Nested;>;",
            "Lcom/foo/Outer<TT;>.Inner;",
        ]
        var checked = 0
        for input in inputs {
            let lean = LeanSignatureClassRefsPlanner.classReferences(in: input)
            let legacy = LeanSignatureClassRefsPlanner.fallbackClassReferences(in: input)
            if let lean, lean == legacy {
                checked += 1
            } else {
                Issue.record("mismatch at \(input): lean=\(String(describing: lean)) legacy=\(legacy)")
            }
        }
        #expect(checked == inputs.count)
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
