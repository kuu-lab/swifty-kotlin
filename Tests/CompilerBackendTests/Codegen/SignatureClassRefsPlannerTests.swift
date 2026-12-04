import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature class references planner")
struct SignatureClassRefsPlannerTests {
    @Test
    func serializedReferencesCanExceedTheSignatureByteCount() {
        let references = LeanSignatureClassRefsPlanner.classReferences(in: "Ljava/util/List<TT;>;")
        #expect(references == ["java/util/List"])
    }

    @Test
    func preservesNestedClassReferencesInLongSignatures() {
        let outer = String(repeating: "A", count: 2050)
        let signature = "L\(outer)<LB<TT;>.C;>;"
        #expect(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: signature) == [outer, "B", "B$C"])
    }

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
        for input in inputs {
            let lean = LeanSignatureClassRefsPlanner.classReferences(in: input)
            let legacy = LeanSignatureClassRefsPlanner.fallbackClassReferences(in: input)
            #expect(lean == legacy, "signature: \(input)")
        }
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

extension JVMBackendTests {
    @Test
    func emitsClassfileWithExpandedGenericSignatureReferences() throws {
        try withWorkspace { root in
            let (exit, diagnostics) = try compile("""
            class GenericSignaturePayload<T>(val value: T)
            fun payload(): GenericSignaturePayload<String> = GenericSignaturePayload("value")
            """, root: root, mode: .jvmJar)
            #expect(exit == 0, "\(diagnostics.map(\.message))")
        }
    }
}

private extension LeanSignatureClassRefsPlanner {
    static func fallbackClassReferences(in signature: String) -> Set<String> {
        let characters = Array(signature)
        var references: Set<String> = []

        func parseType(at start: Int) -> Int {
            guard start < characters.count else { return start }
            switch characters[start] {
            case "[":
                return parseType(at: start + 1)
            case "T":
                var index = start + 1
                while index < characters.count, characters[index] != ";", characters[index] != ":" { index += 1 }
                return index < characters.count && characters[index] == ";" ? index + 1 : start + 1
            case "L":
                var index = start + 1
                var name = ""
                while index < characters.count {
                    switch characters[index] {
                    case ";":
                        if !name.isEmpty { references.insert(name) }
                        return index + 1
                    case "<":
                        if !name.isEmpty { references.insert(name) }
                        index += 1
                        while index < characters.count, characters[index] != ">" {
                            let next = parseType(at: index)
                            index = next > index ? next : index + 1
                        }
                        if index < characters.count { index += 1 }
                    case ".":
                        name += "$"
                        index += 1
                    default:
                        name.append(characters[index])
                        index += 1
                    }
                }
                if !name.isEmpty { references.insert(name) }
                return index
            case "+", "-":
                return parseType(at: start + 1)
            default:
                return start + 1
            }
        }

        var index = 0
        while index < characters.count {
            let next = parseType(at: index)
            index = next > index ? next : index + 1
        }
        return references
    }
}
