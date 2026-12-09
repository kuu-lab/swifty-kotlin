import Foundation

package struct LeanDeclarationGraphDraft {
    package let id: String
    package let name: String
    package let identifiers: Set<String>

    package init(id: String, name: String, identifiers: Set<String>) {
        self.id = id
        self.name = name
        self.identifiers = identifiers
    }
}

extension LeanParser {
    static func declarationReferenceEdges(
        declarations: [LeanDeclarationGraphDraft],
        conventionNames: Set<String>
    ) -> [Set<String>]? {

        var tokenValues: [String: UInt64] = [:]
        var tokenStrings: [UInt64: String] = [:]
        func token(for string: String) -> UInt64 {
            if let existing = tokenValues[string] { return existing }
            let value = UInt64(tokenValues.count)
            tokenValues[string] = value
            tokenStrings[value] = string
            return value
        }

        var input: [UInt64] = [UInt64(declarations.count)]
        for declaration in declarations {
            input.append(token(for: declaration.id))
            input.append(token(for: declaration.name))
            let identifiers = declaration.identifiers.sorted().map(token(for:))
            input.append(UInt64(identifiers.count))
            input.append(contentsOf: identifiers)
        }
        let conventions = conventionNames.sorted().map(token(for:))
        input.append(UInt64(conventions.count))
        input.append(contentsOf: conventions)

        let outputCapacity = declarations.count * declarations.count + declarations.count
        guard let result = runScan(
            DeclarationReferenceEdgesInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0 else { return nil }
        let output = result.output
        let wordCount = output.count

        var offset = 0
        var rows: [Set<String>] = []
        rows.reserveCapacity(declarations.count)
        for _ in declarations {
            guard offset < Int(wordCount) else { return nil }
            let referenceCount = Int(output[offset])
            offset += 1
            guard referenceCount <= declarations.count, offset + referenceCount <= Int(wordCount) else { return nil }
            var references = Set<String>()
            for _ in 0..<referenceCount {
                guard let id = tokenStrings[output[offset]] else { return nil }
                references.insert(id)
                offset += 1
            }
            rows.append(references)
        }
        guard offset == Int(wordCount) else { return nil }
        return rows
    }
}

package func buildDeclarationReferenceEdgesWithLean(
    declarations: [LeanDeclarationGraphDraft],
    conventionNames: Set<String>
) -> [Set<String>]? {
    LeanParser.declarationReferenceEdges(declarations: declarations, conventionNames: conventionNames)
}
