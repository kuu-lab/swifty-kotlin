extension LeanParser {
    static func canScanDeferredJVMInlineBody(
        for function: FunDecl, hasDirectAssignment: Bool
    ) -> Bool {
        let input = JVMInlineBodyHeaderInput(
            isInline: function.isInline,
            hasAnnotations: !function.annotations.isEmpty,
            hasContextReceivers: !function.contextReceivers.isEmpty,
            hasDefaultArgument: function.valueParams.contains { $0.defaultValue != nil },
            hasDirectAssignment: hasDirectAssignment
        )
        return requireLeanResult(bindings?.scalars.jVMInlineBodyHeader.call(input)).eligible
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
