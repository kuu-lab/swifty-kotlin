extension LeanParser {
    struct AnnotationHead {
        let name: Range<Int>
        let useSiteTargetIndex: Int?
        let invalidUseSiteTargetIndex: Int?
    }

    private typealias EmitAnnotationHead = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int, Int) -> Void
    private typealias ScanAnnotationHead = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, EmitAnnotationHead, Int, Int, UInt8
    ) -> UInt64

    private static let scanAnnotationHeadEntry = featureSymbol(
        "kswiftk_lean_parser_annotation_head", as: ScanAnnotationHead.self
    )

    private struct AnnotationHeadInput {
        let tokens: [Token]
        let interner: StringInterner
        var head: AnnotationHead?
    }

    private static let readAnnotationHeadToken: ReadToken = { state, index in
        let input = state.assumingMemoryBound(to: AnnotationHeadInput.self).pointee
        guard input.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }

        let token = input.tokens[index]
        let code = tokenCode(token.kind).rawValue
        guard let text = AnnotationParsingSupport.tokenText(token, interner: input.interner) else {
            return code
        }
        return code | 512 | (SoftKeyword.useSiteTargetNames.contains(text) ? 1024 : 0)
    }

    private static let emitAnnotationHead: EmitAnnotationHead = { state, nameStart, nameEnd, target, invalidTarget in
        state.assumingMemoryBound(to: AnnotationHeadInput.self).pointee.head = AnnotationHead(
            name: nameStart ..< nameEnd,
            useSiteTargetIndex: target == 0 ? nil : target,
            invalidUseSiteTargetIndex: invalidTarget == 0 ? nil : invalidTarget
        )
    }

    static func scanAnnotationHead(
        _ tokens: [Token], at start: Int, interner: StringInterner, allowUseSiteTarget: Bool
    ) -> AnnotationHead? {
        guard tokens.indices.contains(start) else { return nil }
        let scan = requireLeanResult(scanAnnotationHeadEntry)
        var input = AnnotationHeadInput(tokens: tokens, interner: interner, head: nil)
        let status = withUnsafeMutablePointer(to: &input) { state in
            scan(
                UnsafeMutableRawPointer(state), readAnnotationHeadToken, emitAnnotationHead,
                tokens.count, start, allowUseSiteTarget ? 1 : 0
            )
        }
        _ = requireLeanResult(status == 0 ? status : nil)
        return input.head
    }
}
