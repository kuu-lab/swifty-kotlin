import CompilerJVMABI

package enum JVMScalarDivisionPlan: Hashable {
    case unavailable, jdk, floatingModulo

    private init?(wire: UInt8) {
        switch wire {
        case 0: self = .unavailable
        case 1: self = .jdk
        case 2: self = .floatingModulo
        default: return nil
        }
    }

    package enum Operation: Hashable {
        case floorDiv, mod

        fileprivate var wire: UInt8 {
            switch self {
            case .floorDiv: 1
            case .mod: 2
            }
        }
    }

    package enum Carrier: Hashable {
        case unsupported, byte, short, int, long, float, double

        fileprivate var wire: UInt8 {
            switch self {
            case .unsupported: 0
            case .byte: 1
            case .short: 2
            case .int: 3
            case .long: 4
            case .float: 5
            case .double: 6
            }
        }

        package init(_ type: JVMValueType?) {
            switch type {
            case .byte: self = .byte
            case .short: self = .short
            case .int: self = .int
            case .long: self = .long
            case .float: self = .float
            case .double: self = .double
            default: self = .unsupported
            }
        }
    }

    package enum Declaration: Hashable {
        case unbound, nonUser, user, missing

        fileprivate var wire: UInt8 {
            switch self {
            case .unbound: 0
            case .nonUser: 1
            case .user: 2
            case .missing: 3
            }
        }
    }

    package enum Label: Hashable {
        case positional, other, named

        fileprivate var wire: UInt8 {
            switch self {
            case .positional: 0
            case .other: 1
            case .named: 2
            }
        }

        package init(_ name: String?) {
            switch name {
            case nil: self = .positional
            case "other": self = .other
            default: self = .named
            }
        }
    }

    package init(
        operation: Operation, receiver: Carrier, argument: Carrier, argumentCount: UInt64,
        isSpread: Bool, label: Label, declaration: Declaration, nameCount: UInt64,
        isKotlinPackage: Bool, member: Operation?, owner: Carrier
    ) {
        let input = JVMScalarDivisionInput(
            operation: operation.wire, receiver: receiver.wire, argument: argument.wire,
            argumentCount: argumentCount, isSpread: isSpread, label: label.wire,
            declaration: declaration.wire, nameCount: nameCount, isKotlinPackage: isKotlinPackage,
            member: member?.wire ?? 0, owner: owner.wire
        )
        let result = requireLeanResult(LeanParser.bindings?.scalars.jVMScalarDivision.call(input))
        self = requireLeanResult(Self(wire: result.plan))
    }
}
