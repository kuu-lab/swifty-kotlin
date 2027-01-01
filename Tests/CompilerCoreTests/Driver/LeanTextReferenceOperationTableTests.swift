@testable import CompilerCore
import Testing

struct LeanTextReferenceOperationTableTests {
    private typealias Planner = LeanTextReferenceTargetPlanner

    private func query(_ parameters: [String], receiver: String = "java/lang/String", nullable: Bool = false) -> Planner.Query {
        Planner.Query(
            isTextOperationEligible: true,
            receiverReferenceName: receiver,
            receiverIsNullable: nullable,
            functionName: "probe",
            parameterDescriptors: parameters
        )
    }

    @Test func exactRowsOutrankDefaultsAndKeepOriginalIndices() {
        var trace: [String] = []
        func read<Value>(_ label: String, _ value: Value) -> Value {
            trace.append(label)
            return value
        }
        let table = Planner.makeOperationTable(
            [0, 1, 2, 3],
            name: { read("name:\($0)", "probe") },
            receiver: { read("receiver:\($0)", $0 == 3 ? "String?" : "String") },
            parameters: { read("parameters:\($0)", $0 == 0 ? [0, 1] : [$0 == 1 ? 2 : 3]) },
            descriptor: { read("descriptor:\($0)", $0 == 1 ? "I" : "C") },
            variadic: { read("variadic:\($0)", $0 == 3) },
            hasFallback: { read("fallback:\($0)", $0 == 1) }
        )
        #expect(trace == [
            "name:0", "receiver:0", "parameters:0", "parameters:0",
            "descriptor:0", "variadic:0", "fallback:0", "descriptor:1", "variadic:1", "fallback:1",
            "name:1", "receiver:1", "parameters:1", "parameters:1", "descriptor:2", "variadic:2", "fallback:2",
            "name:2", "receiver:2", "parameters:2", "parameters:2", "descriptor:3", "variadic:3", "fallback:3",
            "name:3", "receiver:3", "parameters:3", "parameters:3", "descriptor:3", "variadic:3", "fallback:3",
        ])
        let before = trace
        #expect(Planner.select(library: nil, query: query(["C"]), operations: table) == .operation(1))
        #expect(Planner.select(library: nil, query: query(["[C"]), operations: table) == .operation(2))
        #expect(Planner.select(library: nil, query: query(["[C"], nullable: true), operations: table) == .operation(3))
        #expect(Planner.select(library: nil, query: query(["I"]), operations: table) == Planner.Decision.none)
        #expect(Planner.select(library: nil, query: query(["C", "I"]), operations: table) == .operation(0))
        #expect(trace == before)
        let defaultsOnly = Planner.makeOperationTable(
            [0], name: { _ in "probe" }, receiver: { _ in "String" },
            parameters: { _ in [0, 1] }, descriptor: { $0 == 0 ? "C" : "I" },
            variadic: { _ in false }, hasFallback: { $0 == 1 }
        )
        #expect(Planner.select(library: nil, query: query(["C"]), operations: defaultsOnly) == .operation(0))
        #expect(Planner.select(library: nil, query: query([]), operations: defaultsOnly) == Planner.Decision.none)
    }

    @Test func verifiedRegexExtensionDecisionPreservesOtherAdaptationsAndGates() {
        let empty = Planner.makeOperationTable([Int](), name: { _ in "" }, receiver: { _ in "" },
            parameters: { _ in [Int]() }, descriptor: { _ in "" }, variadic: { _ in false }, hasFallback: { _ in false })
        var facts = Planner.LibraryFacts(adaptation: 3, hasExtensionReceiver: true, methodIsStatic: true,
            methodIsConstructor: false, methodIsSuspend: false, owner: "kotlin/text/StringsKt",
            name: "split", anyVarargDeclarations: false)
        func select() -> Planner.Decision? { Planner.select(library: facts, query: query([]), operations: empty) }
        #expect(select() == .regexExtension)
        facts.adaptation = 2
        #expect(select() == Planner.Decision.none)
        facts.adaptation = 3
        facts.hasExtensionReceiver = false
        #expect(select() == Planner.Decision.none)
        facts.hasExtensionReceiver = true
        facts.methodIsStatic = false
        #expect(select() == Planner.Decision.none)
        facts.methodIsStatic = true
        facts.methodIsConstructor = true
        #expect(select() == Planner.Decision.none)
        facts.methodIsConstructor = false
        facts.methodIsSuspend = true
        #expect(select() == Planner.Decision.none)
        facts.methodIsSuspend = false
        facts.owner = "kotlin/text/Namesake"
        #expect(select() == Planner.Decision.none)
        facts.owner = "kotlin/text/StringsKt"
        facts.name = "split$default"
        #expect(select() == Planner.Decision.none)
        facts.name = "split"
        facts.anyVarargDeclarations = true
        #expect(select() == Planner.Decision.none)
    }

    @Test func validatesEmptyTableAndPreservesLibraryPriority() {
        let empty = Planner.makeOperationTable(
            [Int](), name: { _ in "" }, receiver: { _ in "" },
            parameters: { _ in [Int]() }, descriptor: { _ in "" },
            variadic: { _ in false }, hasFallback: { _ in false }
        )
        #expect(Planner.select(library: nil, query: query([]), operations: empty) == Planner.Decision.none)
        func library(_ adaptation: UInt64) -> Planner.LibraryFacts {
            .init(adaptation: adaptation, hasExtensionReceiver: true, methodIsStatic: true,
                  methodIsConstructor: false, methodIsSuspend: false, owner: "kotlin/text/StringsKt",
                  name: "probe", anyVarargDeclarations: false)
        }
        #expect(Planner.select(library: library(0), query: query([]), operations: empty) == .facade)
        #expect(Planner.select(library: library(1), query: query([]), operations: empty) == .charIteratorNext)
        #expect(Planner.select(library: library(2), query: query([]), operations: empty) == Planner.Decision.none)
    }
}
