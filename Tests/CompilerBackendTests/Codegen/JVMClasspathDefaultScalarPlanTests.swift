@testable import CompilerCore
import Testing

struct JVMClasspathDefaultScalarPlanTests {
    @Test func projectsNonJVMRowsInOriginalOrderAndSelectsFirstMatch() {
        var trace: [String] = []
        func read<Value>(_ label: String, _ value: Value) -> Value {
            trace.append(label)
            return value
        }
        let selection = LeanJVMClasspathDefault.select(
            name: read("name", "関数"),
            owner: "箱",
            parameters: read("parameters", [42]),
            parameterDescriptor: { read("parameter:\($0)", "J") },
            resultDescriptor: read("result", "I"),
            valueCount: read("values", 1),
            leadingCount: read("leading", 0),
            isStatic: read("static", false),
            isSuspend: read("suspend", false),
            hasContext: read("context", false),
            hasDefault: read("default", true),
            candidates: [0, 1, 2, 3],
            candidateIsStatic: { read("static:\($0)", $0 != 0) },
            candidateName: { read("name:\($0)", "関数$default") },
            candidateDescriptor: { read("descriptor:\($0)", $0 == 1 ? "()I" : "(L箱;JILjava/lang/Object;)I") }
        )
        #expect(selection == 2)
        #expect(trace == [
            "name", "parameters", "parameter:42", "result", "name", "parameters",
            "values", "leading", "static", "suspend", "context", "default",
            "static:0", "name:0", "descriptor:0",
            "static:1", "name:1", "descriptor:1",
            "static:2", "name:2", "descriptor:2",
            "static:3", "name:3", "descriptor:3",
        ])
    }

    @Test func emptyCandidatesAndUnsupportedSignatureDoNotProjectRows() {
        var reads: [String] = []
        func read<Value>(_ label: String, _ value: Value) -> Value {
            reads.append(label)
            return value
        }
        func select(_ candidates: [Int], hasDefault: Bool) -> Int? {
            LeanJVMClasspathDefault.select(
                name: read("name", "m"), owner: "C",
                parameters: read("parameters", [0]), parameterDescriptor: { _ in "J" },
                resultDescriptor: "I", valueCount: 1, leadingCount: 0,
                isStatic: true, isSuspend: false, hasContext: false, hasDefault: hasDefault,
                candidates: candidates,
                candidateIsStatic: { _ in read("candidate", true) },
                candidateName: { _ in "m$default" },
                candidateDescriptor: { _ in "(JILjava/lang/Object;)I" }
            )
        }
        #expect(select([], hasDefault: true) == nil)
        #expect(reads.isEmpty)
        #expect(select([0], hasDefault: false) == nil)
        #expect(reads == ["name", "parameters", "name", "parameters"])
    }
}
