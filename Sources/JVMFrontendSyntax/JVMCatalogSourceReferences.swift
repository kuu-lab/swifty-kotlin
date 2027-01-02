import CompilerSyntaxModel
import Foundation

/// Owns the syntax-level demand scan for optional JVM catalog declarations.
/// The caller supplies user sources and the shared lexer/interner; no catalog
/// entries, classfile metadata or compilation context are needed here.
package enum JVMCatalogSourceReferences {
    private static let rangeFunctionIdentifiers: Set<String> = ["reversed", "step", "contains", "all"]
    private static let rangeTypeIdentifiers: Set<String> = ["ClosedRange", "IntRange", "LongRange", "CharRange", "IntProgression", "LongProgression", "CharProgression"]

    package static func collect(
        identifiers: Set<String>,
        sources: some Sequence<(FileID, Data)>,
        lex: (FileID, Data) -> (tokens: [Token], resolve: (InternedString) -> String)
    ) -> Set<String> {
        guard !identifiers.isEmpty else { return [] }
        var referenced: Set<String> = []
        for (file, contents) in sources {
            let text = String(decoding: contents, as: UTF8.self)
            let mightUseRangeOperator = identifiers.contains("rangeTo") && text.contains("..")
            guard mightUseRangeOperator || text.contains("downTo") || identifiers.contains(where: { text.contains($0) }) else { continue }
            let lexed = lex(file, contents)
            var fileReferences: Set<String> = []
            var hasRangeType = false
            var hasDescendingRange = false
            var hasMembershipOperator = false
            var beginsForHeader = false
            var forHeaderParentheses: [Bool] = []
            var literalRangeTypes: Set<String> = []
            let tokens = lexed.tokens
            for (index, token) in tokens.enumerated() {
                switch token.kind {
                case .keyword(.for):
                    beginsForHeader = true
                case .symbol(.lParen):
                    forHeaderParentheses.append(beginsForHeader)
                    beginsForHeader = false
                case .symbol(.rParen):
                    if !forHeaderParentheses.isEmpty { forHeaderParentheses.removeLast() }
                    beginsForHeader = false
                case let .identifier(name), let .backtickedIdentifier(name):
                    let name = lexed.resolve(name)
                    if identifiers.contains(name) { fileReferences.insert(name) }
                    if rangeTypeIdentifiers.contains(name) { hasRangeType = true }
                    if name == "downTo" { hasDescendingRange = true }
                    beginsForHeader = false
                case .keyword(.in):
                    if forHeaderParentheses.last != true { hasMembershipOperator = true }
                    beginsForHeader = false
                case .symbol(.dotDot), .symbol(.dotDotLt):
                    if identifiers.contains("rangeTo") { fileReferences.insert("rangeTo") }
                    let operands = [index - 1, index + 1].filter(tokens.indices.contains)
                    for operand in operands {
                        switch tokens[operand].kind {
                        case .intLiteral: literalRangeTypes.insert("IntRange")
                        case .charLiteral: literalRangeTypes.insert("CharRange")
                        case .longLiteral: literalRangeTypes.insert("LongRange")
                        default: break
                        }
                    }
                    beginsForHeader = false
                default:
                    beginsForHeader = false
                    break
                }
            }
            let hasKotlinRangesImport = text.range(
                of: #"(?m)^\s*import\s+kotlin\s*\.\s*ranges\s*\."#,
                options: .regularExpression
            ) != nil
            let usesDescendingRangeFunctions = hasDescendingRange
                && (!fileReferences.isDisjoint(with: rangeFunctionIdentifiers) || hasMembershipOperator)
            if !fileReferences.isDisjoint(with: rangeFunctionIdentifiers) {
                fileReferences.formUnion(literalRangeTypes.intersection(identifiers))
            }
            let hasRangeContext = hasRangeType || hasKotlinRangesImport || usesDescendingRangeFunctions
                || fileReferences.contains("rangeTo")
            if hasRangeContext {
                referenced.formUnion(fileReferences)
                if usesDescendingRangeFunctions && hasMembershipOperator && identifiers.contains("contains") {
                    referenced.insert("contains")
                }
            } else {
                referenced.formUnion(fileReferences.subtracting(rangeFunctionIdentifiers))
            }
            if referenced == identifiers { break }
        }
        return referenced
    }
}
