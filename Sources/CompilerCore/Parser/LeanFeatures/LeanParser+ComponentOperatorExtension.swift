import Foundation

extension LeanParser {
    typealias ComponentExtensionFacts = (isFunction: Bool, isOperator: Bool, receiverMatches: Bool)

    private typealias LoadComponentFallback = @convention(c) (UnsafeMutableRawPointer) -> Int
    private typealias ReadComponentCandidate = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias SelectComponentExtension = @convention(c) (
        UnsafeMutableRawPointer, Int, LoadComponentFallback, ReadComponentCandidate
    ) -> UInt64

    private static let componentExtensionEntry = featureSymbol(
        "kswiftk_lean_parser_select_component_extension", as: SelectComponentExtension.self
    )

    private struct ComponentExtensionInput {
        var candidates: [SymbolID]
        let fallback: () -> [SymbolID]
        let facts: (SymbolID) -> ComponentExtensionFacts
    }

    static func selectComponentOperatorExtension(
        scoped: [SymbolID],
        fallback: @escaping () -> [SymbolID],
        facts: @escaping (SymbolID) -> ComponentExtensionFacts
    ) -> SymbolID? {
        let select = requireLeanResult(componentExtensionEntry)
        var input = ComponentExtensionInput(candidates: scoped, fallback: fallback, facts: facts)
        let selected = withUnsafeMutablePointer(to: &input) { pointer in
            select(
                UnsafeMutableRawPointer(pointer), scoped.count,
                { context in
                    let input = context.assumingMemoryBound(to: ComponentExtensionInput.self)
                    let candidates = input.pointee.fallback()
                    input.pointee.candidates = candidates
                    return candidates.count
                },
                { context, index in
                    let input = context.assumingMemoryBound(to: ComponentExtensionInput.self).pointee
                    let candidate = input.candidates[index]
                    let facts = input.facts(candidate)
                    // The low three bits carry eligibility facts below the full symbol bit pattern.
                    var word = UInt64(UInt32(bitPattern: candidate.rawValue)) << 3
                    if facts.isFunction { word |= 1 }
                    if facts.isOperator { word |= 2 }
                    if facts.receiverMatches { word |= 4 }
                    return word
                }
            )
        }
        if selected == 0 { return nil }
        let rawValue = requireLeanResult(UInt32(exactly: selected - 1))
        return SymbolID(rawValue: Int32(bitPattern: rawValue))
    }
}
