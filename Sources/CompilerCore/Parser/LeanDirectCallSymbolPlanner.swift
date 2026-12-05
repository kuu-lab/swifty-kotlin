import Foundation

public enum LeanDirectCallSymbolPlanner {
    public struct Facts: Equatable {
        public let isRuntimeName: Bool
        public let hasValidSymbol: Bool
        public let symbolNameMatchesCallee: Bool
        public let functionLinkNameMatchesCallee: Bool
        public let internalLookupMatchesSymbol: Bool
        public let calleeHasRealTarget: Bool
        public let isFunctionValueInvoke: Bool
        public let isSequenceBuilderRuntimeCall: Bool

        public init(
            isRuntimeName: Bool,
            hasValidSymbol: Bool,
            symbolNameMatchesCallee: Bool,
            functionLinkNameMatchesCallee: Bool,
            internalLookupMatchesSymbol: Bool,
            calleeHasRealTarget: Bool,
            isFunctionValueInvoke: Bool,
            isSequenceBuilderRuntimeCall: Bool
        ) {
            self.isRuntimeName = isRuntimeName
            self.hasValidSymbol = hasValidSymbol
            self.symbolNameMatchesCallee = symbolNameMatchesCallee
            self.functionLinkNameMatchesCallee = functionLinkNameMatchesCallee
            self.internalLookupMatchesSymbol = internalLookupMatchesSymbol
            self.calleeHasRealTarget = calleeHasRealTarget
            self.isFunctionValueInvoke = isFunctionValueInvoke
            self.isSequenceBuilderRuntimeCall = isSequenceBuilderRuntimeCall
        }
    }

    public struct Decision: Equatable {
        public let calleeNamesSymbol: Bool
        public let normalizedSymbol: Bool
    }

    public static func select(_ facts: Facts) -> Decision? {
        guard let result = LeanParser.nativeDirectCallSymbolSelection(
            NativeDirectCallSymbolSelectionInput(
                isRuntimeName: facts.isRuntimeName ? 1 : 0,
                hasValidSymbol: facts.hasValidSymbol ? 1 : 0,
                symbolNameMatchesCallee: facts.symbolNameMatchesCallee ? 1 : 0,
                functionLinkNameMatchesCallee: facts.functionLinkNameMatchesCallee ? 1 : 0,
                internalLookupMatchesSymbol: facts.internalLookupMatchesSymbol ? 1 : 0,
                calleeHasRealTarget: facts.calleeHasRealTarget ? 1 : 0,
                isFunctionValueInvoke: facts.isFunctionValueInvoke ? 1 : 0,
                isSequenceBuilderRuntimeCall: facts.isSequenceBuilderRuntimeCall ? 1 : 0
            )
        ) else {
            return nil
        }
        return Decision(
            calleeNamesSymbol: result.calleeNamesSymbol == 1,
            normalizedSymbol: result.normalizedSymbol == 1
        )
    }
}
