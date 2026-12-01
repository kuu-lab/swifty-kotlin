public enum LeanExternalPhysicalSignaturePlanner {
    public enum ABIKind: UInt64, Equatable {
        case other = 0
        case handle = 1
        case intptr = 2
    }

    public enum TypeResolution: UInt64, Equatable {
        case original = 0
        case any = 1
        case int = 2
    }

    public enum PhysicalKind: UInt64, Equatable {
        case word = 0
        case stringAggregate = 1
        case outPointer = 2
    }

    public struct ParameterInput: Equatable {
        public let logicalStringAggregate: Bool
        public let isVararg: Bool
        public let abiKind: ABIKind

        public init(logicalStringAggregate: Bool, isVararg: Bool, abiKind: ABIKind) {
            self.logicalStringAggregate = logicalStringAggregate
            self.isVararg = isVararg
            self.abiKind = abiKind
        }
    }

    public struct Input: Equatable {
        public let parameters: [ParameterInput]
        public let hasRuntimeSpec: Bool
        public let abiParameterCountMatches: Bool
        public let isRawNumericComparisonHelper: Bool
        public let appendThrownChannel: Bool
        public let returnConversionLogicalStringAggregate: Bool
        public let returnFallbackLogicalStringAggregate: Bool
        public let returnABIKind: ABIKind

        public init(
            parameters: [ParameterInput],
            hasRuntimeSpec: Bool,
            abiParameterCountMatches: Bool,
            isRawNumericComparisonHelper: Bool,
            appendThrownChannel: Bool,
            returnConversionLogicalStringAggregate: Bool,
            returnFallbackLogicalStringAggregate: Bool,
            returnABIKind: ABIKind
        ) {
            self.parameters = parameters
            self.hasRuntimeSpec = hasRuntimeSpec
            self.abiParameterCountMatches = abiParameterCountMatches
            self.isRawNumericComparisonHelper = isRawNumericComparisonHelper
            self.appendThrownChannel = appendThrownChannel
            self.returnConversionLogicalStringAggregate = returnConversionLogicalStringAggregate
            self.returnFallbackLogicalStringAggregate = returnFallbackLogicalStringAggregate
            self.returnABIKind = returnABIKind
        }
    }

    public struct Plan: Equatable {
        public let physicalParameterKinds: [PhysicalKind]
        public let physicalReturnKind: PhysicalKind
        public let parameterResolutions: [TypeResolution]
        public let returnResolution: TypeResolution
    }

    private static func boolWord(_ value: Bool) -> UInt64 {
        value ? 1 : 0
    }

    public static func plan(_ input: Input) -> Plan? {
        let parameters = input.parameters
        let physicalCount = parameters.count + (input.appendThrownChannel ? 1 : 0)
        let outputCapacity = 3 + physicalCount + parameters.count
        var serialized: [UInt64] = [
            UInt64(parameters.count),
            boolWord(input.hasRuntimeSpec),
            boolWord(input.abiParameterCountMatches),
            boolWord(input.isRawNumericComparisonHelper),
            boolWord(input.appendThrownChannel),
            boolWord(input.returnConversionLogicalStringAggregate),
            boolWord(input.returnFallbackLogicalStringAggregate),
            input.returnABIKind.rawValue,
        ]
        for parameter in parameters {
            serialized.append(boolWord(parameter.logicalStringAggregate))
            serialized.append(boolWord(parameter.isVararg))
            serialized.append(parameter.abiKind.rawValue)
        }
        guard let output = LeanParser.externalPhysicalSignaturePlan(serialized, outputCapacity: outputCapacity),
              output.count == outputCapacity,
              output[0] == UInt64(physicalCount),
              let returnResolution = TypeResolution(rawValue: output[1]),
              let physicalReturnKind = PhysicalKind(rawValue: output[2])
        else {
            return nil
        }
        let physicalWords = Array(output[3..<(3 + physicalCount)])
        let physicalParameterKinds = physicalWords.compactMap(PhysicalKind.init(rawValue:))
        guard physicalWords.count == physicalCount,
              physicalParameterKinds.count == physicalCount
        else {
            return nil
        }
        let resolutionStart = 3 + physicalCount
        let resolutionWords = Array(output[resolutionStart..<output.count])
        let parameterResolutions = resolutionWords.compactMap(TypeResolution.init(rawValue:))
        guard resolutionWords.count == parameters.count,
              parameterResolutions.count == parameters.count
        else {
            return nil
        }
        return Plan(
            physicalParameterKinds: physicalParameterKinds,
            physicalReturnKind: physicalReturnKind,
            parameterResolutions: parameterResolutions,
            returnResolution: returnResolution
        )
    }
}
