extension LeanParser {
    static func canScanDeferredJVMInlineBody(
        for function: FunDecl, hasDirectAssignment: Bool
    ) -> Bool {
        let input = JVMInlineBodyHeaderInput(
            isInline: function.isInline ? 1 : 0,
            hasAnnotations: function.annotations.isEmpty ? 0 : 1,
            hasContextReceivers: function.contextReceivers.isEmpty ? 0 : 1,
            hasDefaultArgument: function.valueParams.contains { $0.defaultValue != nil } ? 1 : 0,
            hasDirectAssignment: hasDirectAssignment ? 1 : 0
        )
        return requireLeanResult(bindings?.scalars.jVMInlineBodyHeader.call(input)).eligible == 1
    }

    static func canDeferJVMInlineBody(
        _ groups: [(raw: [Token], filtered: [Token])], interner: StringInterner
    ) -> Bool {
        let input = JVMInlineBodyDeferralInput(
            tokenKinds: groups.flatMap { group in
                group.raw.lazy.map { jvmInlineBodyTokenKind($0.kind, interner: interner) }
            },
            statementGroupCount: UInt64(groups.count)
        )
        return requireLeanResult(runScan(input)).eligible
    }

    private static func jvmInlineBodyTokenKind(_ kind: TokenKind, interner: StringInterner) -> UInt8 {
        switch kind {
        case .keyword(.class): 1
        case .keyword(.interface): 2
        case .keyword(.object): 3
        case .keyword(.typealias): 4
        case .keyword(.super): 5
        case let .identifier(name), let .backtickedIdentifier(name):
            interner.resolve(name) == "contract" ? 6 : 7
        default: 0
        }
    }
}
