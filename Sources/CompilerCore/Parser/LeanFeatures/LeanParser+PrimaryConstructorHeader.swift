extension LeanParser {
    private typealias EmitPrimaryConstructorHeaderItem = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int, Int, Int, Int, Int
    ) -> Void
    private typealias ScanPrimaryConstructorHeader = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, EmitPrimaryConstructorHeaderItem, Int, Int
    ) -> UInt64

    private static let scanPrimaryConstructorHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_primary_constructor_header", as: ScanPrimaryConstructorHeader.self
    )

    struct PrimaryConstructorHeaderScan: Equatable {
        struct AnnotationRange: Equatable {
            let start: Int
            let name: Range<Int>
            let argumentsStart: Int
            let end: Int
        }

        let stopIndex: Int
        let modifierIndices: [Int]
        let annotations: [AnnotationRange]
    }

    private struct PrimaryConstructorHeaderInput {
        let tokens: [Token]
        let interner: StringInterner
        var modifierIndices: [Int] = []
        var annotations: [PrimaryConstructorHeaderScan.AnnotationRange] = []
    }

    private static let readPrimaryConstructorHeaderToken: ReadToken = { state, index in
        let input = state.assumingMemoryBound(to: PrimaryConstructorHeaderInput.self).pointee
        guard input.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let token = input.tokens[index]
        let code: TokenCode = switch token.kind {
        case .keyword(.constructor), .softKeyword(.constructor): .constructorKeyword
        case let .keyword(keyword): BuildASTPhase.modifier(for: keyword) == nil ? .other : .modifier
        // A token in the buffer must not act as the end-of-buffer sentinel.
        case .eof: .other
        default: tokenCode(token.kind)
        }
        var result = code.rawValue
        if let text = AnnotationParsingSupport.tokenText(token, interner: input.interner) {
            result |= 512
            if SoftKeyword.useSiteTargetNames.contains(text) { result |= 1024 }
        }
        return result
    }

    private static let emitPrimaryConstructorHeaderItem: EmitPrimaryConstructorHeaderItem = {
        state, isAnnotation, start, nameStart, nameEnd, argumentsStart, end in
        let input = state.assumingMemoryBound(to: PrimaryConstructorHeaderInput.self)
        if isAnnotation == 0 {
            input.pointee.modifierIndices.append(start)
        } else {
            input.pointee.annotations.append(.init(
                start: start, name: nameStart ..< nameEnd, argumentsStart: argumentsStart, end: end
            ))
        }
    }

    static func scanPrimaryConstructorHeader(
        _ tokens: [Token], afterClassAt classIndex: Int, interner: StringInterner, diagnostics: DiagnosticEngine?
    ) -> PrimaryConstructorHeaderScan? {
        let range = tokens[classIndex].rangeIfAvailable
        guard let scan = scanPrimaryConstructorHeaderEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        var input = PrimaryConstructorHeaderInput(tokens: tokens, interner: interner)
        let result = withUnsafeMutablePointer(to: &input) { state in
            scan(
                UnsafeMutableRawPointer(state), readPrimaryConstructorHeaderToken, emitPrimaryConstructorHeaderItem,
                tokens.count, classIndex + 1
            )
        }
        guard let stop = Int(exactly: result), (classIndex + 1 ... tokens.count).contains(stop) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return PrimaryConstructorHeaderScan(
            stopIndex: stop, modifierIndices: input.modifierIndices, annotations: input.annotations
        )
    }
}
