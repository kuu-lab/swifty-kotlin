import Testing
@testable import CompilerCore

@Suite("Text reference selection Lean migration")
struct TextReferenceSelectionLeanMigrationTests {
    private typealias Planner = LeanTextReferenceTargetPlanner

    private func receiverInput(for spelling: String) -> (String, Bool)? {
        switch spelling {
        case "String": return ("java/lang/String", false)
        case "String?": return ("java/lang/String", true)
        case "CharSequence": return ("java/lang/CharSequence", false)
        case "CharSequence?": return ("java/lang/CharSequence", true)
        case "CharArray": return ("[C", false)
        default: return nil
        }
    }

    private func query(
        name: String,
        receiverSpelling: String,
        descriptors: [String],
        path: String? = "<kswiftk-jvm>/text/Strings.kt"
    ) -> Planner.Query? {
        guard let (referenceName, nullable) = receiverInput(for: receiverSpelling) else { return nil }
        return Planner.Query(
            sourcePath: path,
            receiverReferenceName: referenceName,
            receiverIsNullable: nullable,
            functionName: name,
            parameterDescriptors: descriptors
        )
    }

    @Test("unmapped receivers and foreign sources reject")
    func rejectionInputs() {
        let foreignPath = Planner.Query(
            sourcePath: "src/main/kotlin/App.kt",
            receiverReferenceName: "java/lang/String",
            receiverIsNullable: false,
            functionName: "trim",
            parameterDescriptors: []
        )
        #expect(Planner.select(library: nil, query: foreignPath) == Planner.Decision.none)
        let missingSite = Planner.Query(
            sourcePath: nil,
            receiverReferenceName: "java/lang/String",
            receiverIsNullable: false,
            functionName: "trim",
            parameterDescriptors: []
        )
        #expect(Planner.select(library: nil, query: missingSite) == Planner.Decision.none)
        let unmappedReceiver = Planner.Query(
            sourcePath: "<kswiftk-jvm>/text/Strings.kt",
            receiverReferenceName: "java/lang/Integer",
            receiverIsNullable: false,
            functionName: "trim",
            parameterDescriptors: []
        )
        #expect(Planner.select(library: nil, query: unmappedReceiver) == Planner.Decision.none)
        let missingReceiver = Planner.Query(
            sourcePath: "<kswiftk-jvm>/text/Strings.kt",
            receiverReferenceName: nil,
            receiverIsNullable: false,
            functionName: "trim",
            parameterDescriptors: []
        )
        #expect(Planner.select(library: nil, query: missingReceiver) == Planner.Decision.none)
    }

    private func facadeFacts() -> Planner.LibraryFacts {
        Planner.LibraryFacts(
            adaptation: 0,
            hasExtensionReceiver: true,
            methodIsStatic: true,
            methodIsConstructor: false,
            methodIsSuspend: false,
            owner: "kotlin/text/StringsKt",
            name: "isBlank",
            anyVarargDeclarations: false
        )
    }

    private func libraryQuery() -> Planner.Query {
        Planner.Query(sourcePath: nil, receiverReferenceName: nil, receiverIsNullable: false, functionName: "", parameterDescriptors: [])
    }

    @Test("library facade gates require compatible declarations")
    func libraryFacadeGateMatrix() {
        let base = facadeFacts()
        #expect(Planner.select(library: base, query: libraryQuery()) == .facade)

        var mutations: [Planner.LibraryFacts] = []
        var copy = base
        copy.adaptation = 1
        mutations.append(copy)
        copy = base
        copy.adaptation = 2
        mutations.append(copy)
        copy = base
        copy.hasExtensionReceiver = false
        mutations.append(copy)
        copy = base
        copy.methodIsStatic = false
        mutations.append(copy)
        copy = base
        copy.methodIsConstructor = true
        mutations.append(copy)
        copy = base
        copy.methodIsSuspend = true
        mutations.append(copy)
        copy = base
        copy.owner = "kotlin/collections/CollectionsKt"
        mutations.append(copy)
        copy = base
        copy.name = "isBlank$default"
        mutations.append(copy)
        copy = base
        copy.anyVarargDeclarations = true
        mutations.append(copy)
        #expect(Planner.select(library: mutations[0], query: libraryQuery()) == .charIteratorNext)
        for mutated in mutations.dropFirst() {
            #expect(Planner.select(library: mutated, query: libraryQuery()) == Planner.Decision.none)
        }
    }

    @Test("a failing library entry never falls through to the operation scan")
    func declarationPriority() {
        var facts = facadeFacts()
        facts.adaptation = 2
        let matchingQuery = query(name: "trim", receiverSpelling: "String", descriptors: [], path: "<kswiftk-jvm>/text/Strings.kt")
        #expect(matchingQuery != nil)
        if let matchingQuery {
            if case .operation? = Planner.select(library: nil, query: matchingQuery) {
                #expect(Planner.select(library: facts, query: matchingQuery) == Planner.Decision.none)
            } else {
                Issue.record("Expected trim to resolve without a library declaration")
            }
        }
    }

    @Test("charIteratorNext adaptation wins regardless of other facts")
    func charIteratorPriority() {
        let facts = Planner.LibraryFacts(
            adaptation: 1,
            hasExtensionReceiver: false,
            methodIsStatic: false,
            methodIsConstructor: true,
            methodIsSuspend: true,
            owner: "kotlin/collections/CharIterator",
            name: "$next$",
            anyVarargDeclarations: true
        )
        #expect(Planner.select(library: facts, query: libraryQuery()) == .charIteratorNext)
    }

    @Test("realistic trailing-default references resolve to their production rows")
    func productionRowSpotChecks() {
        let substringRow = JVMTextOperation.operations.indices.first { index in
            JVMTextOperation.operations[index].name == "substring" && JVMTextOperation.operations[index].parameters.count == 2
        }
        if let sample = query(name: "substring", receiverSpelling: "String", descriptors: ["I"]) {
            if case .operation(let index)? = Planner.select(library: nil, query: sample) {
                #expect(index == substringRow)
            } else {
                Issue.record("substring trailing default must resolve to the substring row")
            }
        }
        if let sample = query(name: "take", receiverSpelling: "String", descriptors: ["I"]) {
            if case .operation(let index)? = Planner.select(library: nil, query: sample) {
                #expect(JVMTextOperation.operations[index].name == "take")
                #expect(JVMTextOperation.operations[index].parameters.count == 1)
            } else {
                Issue.record("take exact reference must resolve")
            }
        }
        if let sample = query(name: "trim", receiverSpelling: "String", descriptors: ["[C"]) {
            if case .operation(let index)? = Planner.select(library: nil, query: sample) {
                #expect(JVMTextOperation.operations[index].name == "trim")
                let hasVariadic = JVMTextOperation.operations[index].parameters.contains(where: \.variadic)
                #expect(hasVariadic)
            } else {
                Issue.record("trim variadic array reference must resolve")
            }
        }
    }
}
