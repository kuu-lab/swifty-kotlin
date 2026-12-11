import Testing
@testable import CompilerCore

@Suite("Text reference selection Lean migration")
struct TextReferenceSelectionLeanMigrationTests {
    private typealias Planner = LeanTextReferenceTargetPlanner

    private func legacyReceiverName(_ referenceName: String, isNullable: Bool) -> String? {
        switch referenceName {
        case "[C": return "CharArray"
        case "java/lang/CharSequence": return isNullable ? "CharSequence?" : "CharSequence"
        case "java/lang/String": return isNullable ? "String?" : "String"
        default: return nil
        }
    }

    private func legacyOperationScan(name: String, receiverName: String, descriptors: [String]) -> Int? {
        let operations = JVMTextOperation.operations
        let exact = operations.indices.first { index in
            let op = operations[index]
            guard op.name == name, op.receiver == receiverName, op.parameters.count == descriptors.count else { return false }
            return zip(descriptors, op.parameters).allSatisfy { actual, parameter in
                actual == parameter.type.descriptor || (parameter.variadic && actual == "[" + parameter.type.descriptor)
            }
        }
        if let exact { return exact }
        return operations.indices.first { index in
            let op = operations[index]
            guard op.name == name, op.receiver == receiverName, op.parameters.count > descriptors.count else { return false }
            return zip(descriptors, op.parameters).allSatisfy { $0 == $1.type.descriptor && !$1.variadic }
                && op.parameters.dropFirst(descriptors.count).allSatisfy { $0.fallback != nil }
        }
    }

    private func legacySelect(query: Planner.Query) -> Planner.Decision {
        guard let path = query.sourcePath, path.hasPrefix("<kswiftk-jvm>/text"),
              let referenceName = query.receiverReferenceName,
              let receiverName = legacyReceiverName(referenceName, isNullable: query.receiverIsNullable)
        else { return .none }
        guard let index = legacyOperationScan(name: query.functionName, receiverName: receiverName, descriptors: query.parameterDescriptors)
        else { return .none }
        return .operation(index)
    }

    private func legacySelectLibrary(facts: Planner.LibraryFacts) -> Planner.Decision {
        if facts.adaptation == 1 { return .charIteratorNext }
        guard facts.adaptation == 0, facts.hasExtensionReceiver, facts.methodIsStatic,
              !facts.methodIsConstructor, !facts.methodIsSuspend,
              facts.owner.hasPrefix("kotlin/text/"), !facts.name.contains("$"),
              !facts.anyVarargDeclarations
        else { return .none }
        return .facade
    }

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

    private func expectParity(_ query: Planner.Query, _ label: String) {
        let lean = Planner.select(library: nil, query: query)
        #expect(lean == legacySelect(query: query), Comment(rawValue: label))
    }

    @Test("every table row exact-match reconstruction agrees with the legacy scan")
    func exactMatchParityAcrossWholeTable() {
        var covered = 0
        for operation in JVMTextOperation.operations {
            let descriptors = operation.parameters.map(\.type.descriptor)
            guard let sample = query(name: operation.name, receiverSpelling: operation.receiver, descriptors: descriptors) else { continue }
            expectParity(sample, "\(operation.name) on \(operation.receiver) exact \(descriptors)")
            covered += 1
        }
        #expect(covered == JVMTextOperation.operations.count)
    }

    @Test("variadic rows also match the already-spread array shape")
    func variadicArrayToleranceParity() {
        var covered = 0
        for operation in JVMTextOperation.operations {
            guard operation.parameters.contains(where: \.variadic) else { continue }
            let descriptors = operation.parameters.map { $0.variadic ? "[" + $0.type.descriptor : $0.type.descriptor }
            guard let sample = query(name: operation.name, receiverSpelling: operation.receiver, descriptors: descriptors) else { continue }
            expectParity(sample, "\(operation.name) variadic array \(descriptors)")
            covered += 1
        }
        #expect(covered > 0)
    }

    @Test("trailing-default reconstructions agree with the legacy scan")
    func trailingDefaultParity() {
        var covered = 0
        for operation in JVMTextOperation.operations {
            guard !operation.parameters.isEmpty else { continue }
            for supplied in 0 ..< operation.parameters.count {
                let prefix = operation.parameters.prefix(supplied)
                let tail = operation.parameters.dropFirst(supplied)
                guard tail.allSatisfy({ $0.fallback != nil }), prefix.allSatisfy({ !$0.variadic }) else { continue }
                let descriptors = prefix.map(\.type.descriptor)
                guard let sample = query(name: operation.name, receiverSpelling: operation.receiver, descriptors: descriptors) else { continue }
                expectParity(sample, "\(operation.name) trailing default \(descriptors)")
                covered += 1
            }
        }
        #expect(covered > 0)
    }

    @Test("receiver spelling mutations agree with the legacy scan")
    func receiverMutationParity() {
        for operation in JVMTextOperation.operations.prefix(40) {
            let descriptors = operation.parameters.map(\.type.descriptor)
            for spelling in ["String", "String?", "CharSequence", "CharSequence?", "CharArray"] where spelling != operation.receiver {
                guard let sample = query(name: operation.name, receiverSpelling: spelling, descriptors: descriptors) else { continue }
                expectParity(sample, "\(operation.name) receiver mutation to \(spelling)")
            }
        }
    }

    @Test("name and descriptor mutations agree with the legacy scan")
    func descriptorMutationParity() {
        for operation in JVMTextOperation.operations.prefix(40) {
            let descriptors = operation.parameters.map(\.type.descriptor)
            if let wrongName = query(name: operation.name + "X", receiverSpelling: operation.receiver, descriptors: descriptors) {
                expectParity(wrongName, "\(operation.name) wrong name")
            }
            if let missing = query(name: operation.name, receiverSpelling: operation.receiver, descriptors: Array(descriptors.dropLast())) {
                expectParity(missing, "\(operation.name) missing parameter")
            }
            if let extra = query(name: operation.name, receiverSpelling: operation.receiver, descriptors: descriptors + ["I"]) {
                expectParity(extra, "\(operation.name) extra parameter")
            }
            if !descriptors.isEmpty {
                var bogus = descriptors
                bogus[0] = "Lbogus/Type;"
                if let mutated = query(name: operation.name, receiverSpelling: operation.receiver, descriptors: bogus) {
                    expectParity(mutated, "\(operation.name) bogus first descriptor")
                }
            }
        }
    }

    @Test("randomized queries agree with the legacy scan")
    func randomizedParity() {
        var state: UInt64 = 88172645463325252
        func nextRandom() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
        let operations = JVMTextOperation.operations
        let names = Array(Set(operations.map(\.name))) + ["bogus", "trimX"]
        let spellings = ["String", "String?", "CharSequence", "CharSequence?", "CharArray"]
        let descriptorAlphabet = Array(Set(operations.flatMap { $0.parameters.map(\.type.descriptor) })) + ["Lbogus/Type;", "[C", "I"]
        for iteration in 0 ..< 400 {
            let name = names[Int(nextRandom() % UInt64(names.count))]
            let spelling = spellings[Int(nextRandom() % UInt64(spellings.count))]
            let count = Int(nextRandom() % 4)
            let descriptors = (0 ..< count).map { _ in descriptorAlphabet[Int(nextRandom() % UInt64(descriptorAlphabet.count))] }
            guard let sample = query(name: name, receiverSpelling: spelling, descriptors: descriptors) else { continue }
            expectParity(sample, "random \(iteration): \(name) \(spelling) \(descriptors)")
        }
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

    @Test("library facade gates agree with the legacy decision")
    func libraryFacadeGateMatrix() {
        let base = facadeFacts()
        #expect(Planner.select(library: base, query: libraryQuery()) == legacySelectLibrary(facts: base))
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
        for (index, mutated) in mutations.enumerated() {
            #expect(Planner.select(library: mutated, query: libraryQuery()) == legacySelectLibrary(facts: mutated), "mutation \(index)")
        }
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
            #expect(legacySelect(query: matchingQuery) != .none)
            #expect(Planner.select(library: facts, query: matchingQuery) == Planner.Decision.none)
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
