package enum LeanDocumentSymbolPlan {
    package enum Shape: UInt64 {
        case classDecl = 0
        case enumClass = 1
        case interfaceDecl = 2
        case objectDecl = 3
        case functionDecl = 4
        case immutableProperty = 5
        case mutableProperty = 6
        case typeAlias = 7
        case enumEntry = 8
    }

    package enum Role: UInt64 {
        case topLevel = 0
        case enumEntry = 1
        case memberProperty = 2
        case memberFunction = 3
        case nestedClass = 4
        case nestedObject = 5
        case companion = 6
    }

    package struct Candidate {
        let shape: Shape
        let role: Role
        let line: Int
        let character: Int

        package init(shape: Shape, role: Role, line: Int, character: Int) {
            self.shape = shape
            self.role = role
            self.line = line
            self.character = character
        }
    }

    package struct Entry {
        package let index: Int
        package let kind: Int
    }

    package static func plan(
        count: Int,
        isChildren: Bool,
        candidateAt: (Int) -> Candidate
    ) -> [Entry] {
        guard count > 0 else { return [] }
        var words: [UInt64] = []
        words.reserveCapacity(count * 4)
        for index in 0 ..< count {
            let candidate = candidateAt(index)
            words.append(candidate.shape.rawValue)
            words.append(candidate.role.rawValue)
            words.append(UInt64(candidate.line))
            words.append(UInt64(candidate.character))
        }
        guard let result = LeanParser.runScan(
            DocumentSymbolPlanInput(words: words, children: isChildren ? 1 : 0)
        ), result.words.count == count * 2 else {
            preconditionFailure("Lean failed to plan the document symbol group")
        }
        return stride(from: 0, to: result.words.count, by: 2).map {
            Entry(index: Int(result.words[$0]), kind: Int(result.words[$0 + 1]))
        }
    }
}
