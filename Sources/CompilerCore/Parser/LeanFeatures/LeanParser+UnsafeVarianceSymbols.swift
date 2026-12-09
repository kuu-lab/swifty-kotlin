extension LeanParser {
    private typealias ExchangeUnsafeVarianceWord = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt64) -> UInt64
    private typealias CollectUnsafeVarianceSymbols = @convention(c) (
        UInt32, UnsafeMutableRawPointer, ExchangeUnsafeVarianceWord
    ) -> UInt64

    private static let unsafeVarianceSymbolsEntry = featureSymbol(
        "kswiftk_lean_parser_unsafe_variance_symbols", as: CollectUnsafeVarianceSymbols.self
    )

    private final class UnsafeVarianceSource {
        private enum Request: UInt8 {
            case loadReference = 0
            case loadResolvedType = 1
            case child = 2
            case resolve = 3
            case isLocal = 4
            case record = 5
        }

        private let arena: ASTArena
        private let types: TypeSystem
        private let localSymbols: Set<SymbolID>
        private let resolve: (TypeRefID) -> TypeID?
        private var children: [UInt64] = []
        private(set) var result: Set<SymbolID> = []

        init(arena: ASTArena, types: TypeSystem, localSymbols: Set<SymbolID>, resolve: @escaping (TypeRefID) -> TypeID?) {
            self.arena = arena
            self.types = types
            self.localSymbols = localSymbols
            self.resolve = resolve
        }

        func exchange(_ request: UInt8, _ word: UInt64) -> UInt64 {
            switch Request(rawValue: request) {
            case .loadReference:
                return loadReference(TypeRefID(rawValue: Self.rawID(word)))
            case .loadResolvedType:
                return loadResolvedType(TypeID(rawValue: Self.rawID(word)))
            case .child:
                return children[Int(word)]
            case .resolve:
                return resolve(TypeRefID(rawValue: Self.rawID(word))).map { Self.idWord($0.rawValue) } ?? UInt64.max
            case .isLocal:
                return localSymbols.contains(SymbolID(rawValue: Self.rawID(word))) ? 1 : 0
            case .record:
                result.insert(SymbolID(rawValue: Self.rawID(word)))
                return 0
            case nil:
                preconditionFailure("Invalid Lean unsafe variance request: \(request)")
            }
        }

        // Bit 63 marks an annotation or parameter. Bit 62 marks UnsafeVariance or a captured parameter.
        // For branches the word is the child count. Lean copies the children before querying another node.
        private func loadReference(_ id: TypeRefID) -> UInt64 {
            guard let typeRef = arena.typeRef(id) else { return 0 }
            switch typeRef {
            case let .annotated(base, annotations):
                let isUnsafe = annotations.contains { KnownCompilerAnnotation.unsafeVariance.matches($0.name) }
                return (1 << 63) | (isUnsafe ? 1 << 62 : 0) | Self.idWord(base.rawValue)
            case let .functionType(contextReceivers, receiver, params, returnType, _, _):
                children = contextReceivers.map { Self.idWord($0.rawValue) }
                if let receiver {
                    children.append(Self.idWord(receiver.rawValue))
                }
                children.append(contentsOf: params.map { Self.idWord($0.rawValue) })
                children.append(Self.idWord(returnType.rawValue))
            case let .intersection(parts):
                children = parts.map { Self.idWord($0.rawValue) }
            case .named, .qualifiedNamed:
                children = (typeRef.namedType?.args ?? []).map { argument in
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner): Self.idWord(inner.rawValue)
                    case .star: UInt64.max
                    }
                }
            }
            return UInt64(children.count)
        }

        private func loadResolvedType(_ id: TypeID) -> UInt64 {
            switch types.kind(of: id) {
            case let .typeParam(parameter):
                return (1 << 63) | (parameter.capture == nil ? 0 : 1 << 62) | Self.idWord(parameter.symbol.rawValue)
            case let .classType(nominal):
                children = types.allTypeArguments(for: nominal).map { argument in
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner): Self.idWord(inner.rawValue)
                    case .star: UInt64.max
                    }
                }
            case let .functionType(function):
                children = function.contextReceivers.map { Self.idWord($0.rawValue) }
                if let receiver = function.receiver {
                    children.append(Self.idWord(receiver.rawValue))
                }
                children.append(contentsOf: function.params.map { Self.idWord($0.rawValue) })
                children.append(Self.idWord(function.returnType.rawValue))
            case let .kClassType(kClass):
                children = [Self.idWord(kClass.argument.rawValue)]
            case let .intersection(parts):
                children = parts.map { Self.idWord($0.rawValue) }
            default:
                return 0
            }
            return UInt64(children.count)
        }

        private static func idWord(_ raw: Int32) -> UInt64 {
            UInt64(UInt32(bitPattern: raw))
        }

        private static func rawID(_ word: UInt64) -> Int32 {
            Int32(bitPattern: UInt32(truncatingIfNeeded: word))
        }
    }

    static func unsafeVarianceSymbols(
        in root: TypeRefID,
        arena: ASTArena,
        types: TypeSystem,
        localSymbols: Set<SymbolID>,
        resolve: @escaping (TypeRefID) -> TypeID?
    ) -> Set<SymbolID> {
        let collect = requireLeanResult(unsafeVarianceSymbolsEntry)
        let source = UnsafeVarianceSource(arena: arena, types: types, localSymbols: localSymbols, resolve: resolve)
        let status = withExtendedLifetime(source) {
            collect(UInt32(bitPattern: root.rawValue), Unmanaged.passUnretained(source).toOpaque()) { context, request, word in
                Unmanaged<UnsafeVarianceSource>.fromOpaque(context).takeUnretainedValue().exchange(request, word)
            }
        }
        precondition(status == 0, "Lean unsafe variance symbol collection failed")
        return source.result
    }
}
