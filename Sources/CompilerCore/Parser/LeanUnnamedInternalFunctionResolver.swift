public enum LeanUnnamedInternalFunctionResolver {
    public enum Decision: Equatable, Sendable {
        case selected(Int)
        case unresolved
    }

    public static func select(
        argumentTypes: [TypeID?],
        candidates: [[TypeID]]
    ) -> Decision? {
        guard candidates.allSatisfy({ $0.count == argumentTypes.count }) else {
            return nil
        }

        let argumentWords = argumentTypes.flatMap { type -> [UInt64] in
            guard let type else {
                return [0, 0]
            }
            return [1, UInt64(UInt32(bitPattern: type.rawValue))]
        }
        let candidateWords = candidates.flatMap { parameters in
            parameters.map { UInt64(UInt32(bitPattern: $0.rawValue)) }
        }
        let words = [UInt64(argumentTypes.count), UInt64(candidates.count)]
            + argumentWords + candidateWords

        guard let result = LeanParser.runScan(
            UnnamedInternalFunctionResolutionInput(words: words)
        ), result.valid == 1 else {
            return nil
        }
        guard result.selectedIndexPlusOne > 0 else {
            return .unresolved
        }
        let index = result.selectedIndexPlusOne - 1
        guard index < UInt64(candidates.count) else {
            return nil
        }
        return .selected(Int(index))
    }
}
