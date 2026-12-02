public struct RuntimeABILLVMType: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case void, integer, float, double, pointer
    }

    public let kind: Kind
    public let bitWidth: Int
    // Records the C _Nullable annotation. Scalar encoding is outside the C type.
    public let nullablePointer: Bool
}

public struct RuntimeABILLVMCallType: Codable, Equatable, Sendable {
    public struct Parameter: Codable, Equatable, Sendable {
        public enum Role: String, Codable, Sendable {
            case receiver, value, output, thrown
        }

        public let name: String
        public let role: Role
        public let type: RuntimeABILLVMType
    }

    public let returnType: RuntimeABILLVMType
    public let parameters: [Parameter]
}

public extension RuntimeABIParameter {
    var isThrownResult: Bool {
        name == "outThrown" && type == .nullableIntptrPointer
    }

    fileprivate var isOutputResult: Bool {
        switch name {
        case "outLength", "outByteCount", "outHash", "outValue":
            return true
        default:
            return false
        }
    }
}

public extension RuntimeABICType {
    func llvmType(targetLayout: RuntimeABITargetLayout) -> RuntimeABILLVMType {
        let kind: RuntimeABILLVMType.Kind
        let width: Int
        let nullablePointer: Bool
        switch self {
        case .void, .noreturn:
            (kind, width, nullablePointer) = (.void, 0, false)
        case .int32, .uint32:
            (kind, width, nullablePointer) = (.integer, 32, false)
        case .int64, .uint64:
            (kind, width, nullablePointer) = (.integer, 64, false)
        case .intptr:
            (kind, width, nullablePointer) = (.integer, targetLayout.rawValue, false)
        case .float:
            (kind, width, nullablePointer) = (.float, 32, false)
        case .double:
            (kind, width, nullablePointer) = (.double, 64, false)
        case .opaquePointer, .constUInt8Pointer, .constTypeInfoPointer, .constRawPointer:
            (kind, width, nullablePointer) = (.pointer, targetLayout.rawValue, false)
        case .nullableOpaquePointer, .nullableConstUInt8Pointer, .nullableUInt8Pointer,
             .nullableRawPointerPointer, .nullableConstRawPointer, .nullableIntptrPointer:
            (kind, width, nullablePointer) = (.pointer, targetLayout.rawValue, true)
        }
        return RuntimeABILLVMType(kind: kind, bitWidth: width, nullablePointer: nullablePointer)
    }
}

public extension RuntimeABIFunctionSpec {
    // Receiver slots are an explicit prefix supplied by the call site.
    // This describes the C declaration, including slots codegen may adapt.
    func llvmCallType(
        targetLayout: RuntimeABITargetLayout,
        receiverParameterCount: Int
    ) throws -> RuntimeABILLVMCallType {
        guard (0...parameters.count).contains(receiverParameterCount) else {
            throw RuntimeABIContractError.invalidReceiverCount
        }
        let physicalParameters = try parameters.enumerated().map { index, parameter in
            let type = parameter.type.llvmType(targetLayout: targetLayout)
            let isReceiver = index < receiverParameterCount
            let role: RuntimeABILLVMCallType.Parameter.Role
            if parameter.name == "outThrown" {
                guard parameter.isThrownResult, index == parameters.count - 1, !isReceiver else {
                    throw RuntimeABIContractError.invalidParameter(parameter.name)
                }
                role = .thrown
            } else if parameter.isOutputResult {
                guard type.kind == .pointer, !isReceiver else {
                    throw RuntimeABIContractError.invalidParameter(parameter.name)
                }
                role = .output
            } else {
                guard type.kind != .void else {
                    throw RuntimeABIContractError.invalidParameter(parameter.name)
                }
                role = isReceiver ? .receiver : .value
            }
            return RuntimeABILLVMCallType.Parameter(name: parameter.name, role: role, type: type)
        }
        return RuntimeABILLVMCallType(
            returnType: returnType.llvmType(targetLayout: targetLayout),
            parameters: physicalParameters
        )
    }
}
