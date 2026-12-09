extension LeanParser {
    private typealias ReadInlineArgumentDefinition =
        @convention(c) (UnsafeRawPointer, Int, UInt32) -> UInt64

    private typealias InlineArgumentAlreadyUnboxed = @convention(c) (
        UnsafeRawPointer?, Int, UInt32, ReadInlineArgumentDefinition, UnsafePointer<UInt32>?, Int
    ) -> UInt64

    private static let inlineArgumentAlreadyUnboxedEntry = featureSymbol(
        "kswiftk_lean_parser_inline_argument_already_unboxed", as: InlineArgumentAlreadyUnboxed.self
    )

    private static let readInlineArgumentDefinition: ReadInlineArgumentDefinition = { context, index, value in
        let instruction = context.assumingMemoryBound(to: KIRInstruction.self)[index]
        switch instruction {
        case let .copy(from, to) where to.rawValue == Int32(bitPattern: value):
            return (1 << 32) | UInt64(UInt32(bitPattern: from.rawValue))
        case let .call(_, callee, _, result?, _, _, _, _) where result.rawValue == Int32(bitPattern: value):
            return (2 << 32) | UInt64(UInt32(bitPattern: callee.rawValue))
        default:
            return 0
        }
    }

    static func inlineArgumentAlreadyUnboxed(
        _ argument: KIRExprID,
        in instructions: [KIRInstruction],
        unboxCallees: Set<InternedString>
    ) -> Bool? {
        guard let entry = inlineArgumentAlreadyUnboxedEntry else { return nil }
        let calleeIDs = unboxCallees.map { UInt32(bitPattern: $0.rawValue) }
        let result = instructions.withUnsafeBufferPointer { body in
            calleeIDs.withUnsafeBufferPointer { callees in
                entry(
                    body.baseAddress.map(UnsafeRawPointer.init), body.count, UInt32(bitPattern: argument.rawValue),
                    readInlineArgumentDefinition, callees.baseAddress, callees.count
                )
            }
        }
        return switch result {
        case 0: false
        case 1: true
        default: nil
        }
    }
}
