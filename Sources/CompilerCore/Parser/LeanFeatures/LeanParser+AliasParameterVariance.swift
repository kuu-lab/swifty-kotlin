extension LeanParser {
    private typealias LoadAliasType = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt64
    private typealias ReadAliasTypeChild = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ComputeAliasParameterVariance = @convention(c) (
        UInt32, UInt32, UInt64, UnsafeMutableRawPointer, LoadAliasType, ReadAliasTypeChild
    ) -> UInt64

    private static let aliasParameterVarianceEntry = featureSymbol(
        "kswiftk_lean_parser_alias_parameter_variance", as: ComputeAliasParameterVariance.self
    )

    private final class AliasTypeSource {
        private let types: TypeSystem
        private(set) var children: [UInt64] = []

        init(types: TypeSystem) {
            self.types = types
        }

        // A set high bit marks a parameter symbol. Otherwise the word is the child count.
        // Lean reads this node's children before requesting another node.
        func load(_ rawType: UInt32) -> UInt64 {
            let type = TypeID(rawValue: Int32(bitPattern: rawType))
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                return (1 << 63) | UInt64(UInt32(bitPattern: parameter.symbol.rawValue))
            case let .classType(nominal):
                let variances = types.nominalTypeParameterVariances(for: nominal.classSymbol)
                children = nominal.args.enumerated().map { index, argument in
                    switch argument {
                    case let .invariant(type):
                        Self.child(type, index < variances.count ? variances[index] : .invariant)
                    case let .out(type):
                        Self.child(type, .out)
                    case let .in(type):
                        Self.child(type, .in)
                    case .star:
                        UInt64(3) << 32
                    }
                }
            case let .functionType(function):
                children = [Self.child(function.returnType, .out)]
                children.append(contentsOf: function.contextReceivers.map { Self.child($0, .in) })
                if let receiver = function.receiver {
                    children.append(Self.child(receiver, .in))
                }
                children.append(contentsOf: function.params.map { Self.child($0, .in) })
            case let .kClassType(kClass):
                children = [Self.child(kClass.argument, .out)]
            case let .intersection(parts):
                children = parts.map { Self.child($0, .out) }
            default:
                children = []
            }
            return UInt64(children.count)
        }

        private static func child(_ type: TypeID, _ variance: TypeVariance) -> UInt64 {
            let direction: UInt64 = switch variance {
            case .invariant: 0
            case .out: 1
            case .in: 2
            }
            return (direction << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        }
    }

    static func aliasParameterVariance(
        _ parameter: SymbolID, in type: TypeID, types: TypeSystem, maxDepth: Int
    ) -> TypeVariance? {
        let compute = requireLeanResult(aliasParameterVarianceEntry)
        let source = AliasTypeSource(types: types)
        let tag = withExtendedLifetime(source) {
            compute(
                UInt32(bitPattern: type.rawValue), UInt32(bitPattern: parameter.rawValue), UInt64(maxDepth),
                Unmanaged.passUnretained(source).toOpaque(),
                { context, type in
                    Unmanaged<AliasTypeSource>.fromOpaque(context).takeUnretainedValue().load(type)
                },
                { context, index in
                    Unmanaged<AliasTypeSource>.fromOpaque(context).takeUnretainedValue().children[index]
                }
            )
        }
        switch tag {
        case 0: return nil
        case 1: return .out
        case 2: return .in
        case 3: return .invariant
        default: preconditionFailure("Invalid Lean alias parameter variance tag: \(tag)")
        }
    }
}
