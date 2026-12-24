import Foundation

enum SemaAnnotationArgument {
    static func value(_ raw: String, parameterName: String? = nil) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if let parameterName {
            let pieces = trimmed.split(separator: "=", maxSplits: 1).map(String.init)
            guard pieces.count == 2,
                  pieces[0].trimmingCharacters(in: .whitespacesAndNewlines) == parameterName
            else {
                return trimmed
            }
            return pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let equalIndex = trimmed.firstIndex(of: "=") else {
            return trimmed
        }
        return String(trimmed[trimmed.index(after: equalIndex)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum CompactIndexScalarCodec {
    static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        let bitPattern = T.Magnitude(truncatingIfNeeded: value)
        let byteCount = MemoryLayout<T>.size
        for start in stride(from: 0, to: byteCount, by: 8) {
            let bits = UInt64(truncatingIfNeeded: bitPattern >> (start * 8))
            guard let encoded = try? LeanParser.wordTransport?.call(CompactIndexScalarEncodeInput(bits: bits)) else {
                preconditionFailure("Lean compact index scalar encoder is unavailable")
            }
            let bytes = SIMD8(encoded.b0, encoded.b1, encoded.b2, encoded.b3, encoded.b4, encoded.b5, encoded.b6, encoded.b7)
            withUnsafeBytes(of: bytes) { data.append(contentsOf: $0.prefix(byteCount - start)) }
        }
    }

    static func integer<T: FixedWidthInteger>(
        _ type: T.Type,
        from raw: UnsafeRawBufferPointer,
        at offset: Int
    ) -> T {
        let byteCount = MemoryLayout<T>.size
        var value: T = 0
        for start in stride(from: 0, to: byteCount, by: 8) {
            func byte(_ index: Int) -> UInt8 {
                start + index < byteCount ? raw[offset + start + index] : 0
            }
            let input = CompactIndexScalarDecodeInput(
                b0: byte(0), b1: byte(1), b2: byte(2), b3: byte(3),
                b4: byte(4), b5: byte(5), b6: byte(6), b7: byte(7)
            )
            guard let decoded = try? LeanParser.wordTransport?.call(input) else {
                preconditionFailure("Lean compact index scalar decoder is unavailable")
            }
            value |= T(truncatingIfNeeded: decoded.bits) << (start * 8)
        }
        return value
    }
}

enum MetadataConstValueCoder {
    static func encode(_ kind: KIRExprKind, resolver: (InternedString) -> String) -> String? {
        switch kind {
        case let .intLiteral(value): LeanParser.encodeMetadataConst(.int, word: UInt64(bitPattern: value))
        case let .longLiteral(value): LeanParser.encodeMetadataConst(.long, word: UInt64(bitPattern: value))
        case let .uintLiteral(value): LeanParser.encodeMetadataConst(.uint, word: value)
        case let .ulongLiteral(value): LeanParser.encodeMetadataConst(.ulong, word: value)
        case let .floatLiteral(value): LeanParser.encodeMetadataConst(.float, word: value.bitPattern)
        case let .doubleLiteral(value): LeanParser.encodeMetadataConst(.double, word: value.bitPattern)
        case let .charLiteral(value): LeanParser.encodeMetadataConst(.char, word: UInt64(value))
        case let .boolLiteral(value): LeanParser.encodeMetadataConst(.bool, word: value ? 1 : 0)
        case let .stringLiteral(value): LeanParser.encodeMetadataConst(.string, word: 0, text: resolver(value))
        default: nil
        }
    }

    static func decode(_ encoded: String, interner: (String) -> InternedString) -> KIRExprKind? {
        guard let decoded = LeanParser.decodeMetadataConst(encoded) else { return nil }
        switch decoded.tag {
        case .int: return .intLiteral(Int64(bitPattern: decoded.word))
        case .long: return .longLiteral(Int64(bitPattern: decoded.word))
        case .uint: return .uintLiteral(decoded.word)
        case .ulong: return .ulongLiteral(decoded.word)
        case .float: return .floatLiteral(Double(bitPattern: decoded.word))
        case .double: return .doubleLiteral(Double(bitPattern: decoded.word))
        case .char: return .charLiteral(UInt32(decoded.word))
        case .bool: return .boolLiteral(decoded.word != 0)
        case .string: return .stringLiteral(interner(decoded.text))
        }
    }
}

extension String {
    package var fnv1a64Hash: UInt64 {
        StableFNV1a64.digest(self)
    }
}

extension MetadataEncoder {
    package static func inlineKIRFileName(for mangledName: String) -> String {
        let safePattern = "^[A-Za-z0-9_-]+$"
        let isSafe = mangledName.range(of: safePattern, options: .regularExpression) != nil
        if isSafe && mangledName.count <= 64 {
            return "\(mangledName).kirbin"
        }
        return "\(mangledName.fnv1a64Hash).kirbin"
    }
}

extension MetadataEncoder {
    func buildRuntimeReflectionRecord(
        for symbol: SemanticSymbol,
        symbols: SymbolTable,
        interner: StringInterner,
        inlineFunctionSymbols: Set<SymbolID>
    ) -> MetadataRecord {
        let policy = LeanParser.runtimeReflectionRecordPolicy
        let inputs = policy.recordInputs(for: symbol.kind)
        let layout = inputs == .nominal ? symbols.nominalLayout(for: symbol.id) : nil
        let superFQNames = inputs == .nominal ? symbols.directSupertypes(for: symbol.id).compactMap {
            symbols.symbol($0)?.fqName.map { interner.resolve($0) }.joined(separator: ".")
        } : []
        let callable: (arity: Int, isSuspend: Bool, isInline: Bool)?
        switch inputs {
        case .nominal, .none:
            callable = nil
        case .function, .constructor:
            let indexedShape = symbols.importedMemberIndexShape(for: symbol.id)
            let signature: FunctionSignature?
            switch policy.signatureLookup(hasIndex: indexedShape != nil) {
            case .knownOnly:
                signature = symbols.functionSignatureIfKnown(for: symbol.id)
            case .materialize:
                signature = symbols.functionSignature(for: symbol.id)
            }
            let projection = policy.callableProjection(
                hasIndex: indexedShape != nil,
                hasSignature: signature != nil,
                signatureSuspend: signature?.isSuspend ?? false,
                symbolSuspend: symbol.flags.contains(.suspendFunction),
                inlineSymbol: inlineFunctionSymbols.contains(symbol.id)
            )
            let arity: Int
            switch projection.aritySource {
            case .signature:
                arity = signature!.parameterTypes.count
            case .index:
                arity = indexedShape!.arity
            case .zero:
                arity = 0
            }
            callable = (arity, projection.isSuspend, projection.isInline)
        }
        return MetadataRecord(
            kind: symbol.kind,
            visibility: symbol.visibility,
            constructorVisibilityInherited: inputs == .constructor
                && symbol.flags.contains(.constructorVisibilityInherited),
            mangledName: "",
            fqName: symbol.fqName.map { interner.resolve($0) }.joined(separator: "."),
            arity: callable?.arity ?? 0,
            isSuspend: callable?.isSuspend ?? false,
            isInline: callable?.isInline ?? false,
            declaredFieldCount: layout?.instanceFieldCount,
            declaredInstanceSizeWords: layout?.instanceSizeWords,
            superFQName: superFQNames.isEmpty ? nil : superFQNames.joined(separator: ","),
            isDataClass: symbol.flags.contains(.dataType),
            isSealedClass: symbol.flags.contains(.sealedType),
            isValueClass: symbol.flags.contains(.valueType)
        )
    }
}

func symbolKindFromMetadataToken(_ token: String) -> SymbolKind? {
    switch token {
    case "package":
        .package
    case "class":
        .class
    case "interface":
        .interface
    case "object":
        .object
    case "enumClass":
        .enumClass
    case "annotationClass":
        .annotationClass
    case "typeAlias":
        .typeAlias
    case "function":
        .function
    case "constructor":
        .constructor
    case "property":
        .property
    case "field":
        .field
    case "backingField":
        .backingField
    case "typeParameter":
        .typeParameter
    case "valueParameter":
        .valueParameter
    case "local":
        .local
    case "label":
        .label
    default:
        nil
    }
}

/// A closed allocation delta: ordinary scalar locals have no callable,
/// nominal, delegate, capture or synthetic-parameter metadata. Lambda and
/// object allocations require a separate contract before they can be joined.
struct SemaWorkerLocalSymbol: Sendable {
    let symbol: SemanticSymbol
    let type: TypeID
}

public enum ContractReturnCondition: String, Equatable, Sendable, Codable {
    case normally, returnsTrue, returnsFalse, returnsNull, returnsNotNull
}

public enum ContractArgumentCondition: String, Equatable, Sendable, Codable {
    case nonNull, booleanTrue, booleanFalse, isType
}

public enum ContractImplicationTarget: Equatable, Sendable, Codable {
    case valueParameter(Int)
    case extensionReceiver
}

public struct ContractImplicationEffect: Equatable, Sendable, Codable {
    public let target: ContractImplicationTarget
    public let returnCondition: ContractReturnCondition
    public let argumentCondition: ContractArgumentCondition

    public let targetType: TypeID?
    public let targetTypeSignature: String?

    public init(parameterIndex: Int, returnCondition: ContractReturnCondition, argumentCondition: ContractArgumentCondition, targetType: TypeID? = nil, targetTypeSignature: String? = nil) {
        self.init(target: .valueParameter(parameterIndex), returnCondition: returnCondition,
                  argumentCondition: argumentCondition, targetType: targetType,
                  targetTypeSignature: targetTypeSignature)
    }

    public init(target: ContractImplicationTarget, returnCondition: ContractReturnCondition,
                argumentCondition: ContractArgumentCondition, targetType: TypeID? = nil,
                targetTypeSignature: String? = nil) {
        self.target = target
        self.returnCondition = returnCondition
        self.argumentCondition = argumentCondition
        self.targetType = targetType
        self.targetTypeSignature = targetTypeSignature
    }
}

public struct ContractNonNullEffect: Equatable, Sendable, Codable {
    public let parameterSymbol: SymbolID
    public let appliesOnAnyReturn: Bool

    public init(parameterSymbol: SymbolID, appliesOnAnyReturn: Bool) {
        self.parameterSymbol = parameterSymbol
        self.appliesOnAnyReturn = appliesOnAnyReturn
    }
}

public enum ContractReturnsEffect: Equatable, Sendable, Codable {
    case returnsNormally
    case returnsBooleanValue(expectedValue: Bool, conditionParameterIndex: Int?)
}

public struct ContractCallsInPlaceEffect: Equatable, Sendable, Codable, CustomStringConvertible {
    public let parameterSymbol: SymbolID
    public let kind: InvocationKind

    public init(parameterSymbol: SymbolID, kind: InvocationKind) {
        self.parameterSymbol = parameterSymbol
        self.kind = kind
    }

    public var description: String {
        return "\(parameterSymbol.rawValue) \(kind.rawValue)"
    }
}

public enum InvocationKind: String, Equatable, Sendable, Codable {
    case atMostOnce = "AT_MOST_ONCE"
    case atLeastOnce = "AT_LEAST_ONCE"
    case exactlyOnce = "EXACTLY_ONCE"
    case unknown = "UNKNOWN"
}

public struct ContractConditionEffect: Equatable, Sendable, Codable, CustomStringConvertible {
    public let conditionParameterIndex: Int

    /// When to apply the smart cast:
    /// - `nil`: applies on any normal return (`returns() implies condition`)
    /// - `true`: applies when function returns true (`returns(true) implies condition`)
    /// - `false`: applies when function returns false (`returns(false) implies condition`)
    public let returnsValue: Bool?

    public init(conditionParameterIndex: Int, returnsValue: Bool? = nil) {
        self.conditionParameterIndex = conditionParameterIndex
        self.returnsValue = returnsValue
    }

    public var description: String {
        return "\(conditionParameterIndex) \(String(describing: returnsValue))"
    }
}

extension SymbolTable {
    func orderedEnumEntrySymbols(owner: SymbolID) -> [SemanticSymbol] {
        let fieldOffsets = nominalLayout(for: owner)?.fieldOffsets ?? [:]
        return children(of: owner)
            .compactMap { symbol($0) }
            .filter { enumOwnerSymbol(for: $0) == owner }
            .sorted(by: {
                let lhsDeclOffset = $0.declSite?.start.offset
                let rhsDeclOffset = $1.declSite?.start.offset
                if let lhsDeclOffset, let rhsDeclOffset, lhsDeclOffset != rhsDeclOffset {
                    return lhsDeclOffset < rhsDeclOffset
                }
                if (lhsDeclOffset == nil) != (rhsDeclOffset == nil) {
                    return lhsDeclOffset != nil
                }
                let lhsFieldOffset = fieldOffsets[$0.id] ?? Int.max
                let rhsFieldOffset = fieldOffsets[$1.id] ?? Int.max
                if lhsFieldOffset != rhsFieldOffset {
                    return lhsFieldOffset < rhsFieldOffset
                }
                return $0.id.rawValue < $1.id.rawValue
            })
    }

    func enumOwnerSymbol(for entrySymbol: SemanticSymbol) -> SymbolID? {
        guard entrySymbol.kind == .field,
              delegateProperty(forStorageSymbol: entrySymbol.id) == nil,
              entrySymbol.fqName.count >= 2
        else {
            return nil
        }
        // A class-delegation storage field (`enum class E : I by expr`)
        // is a `.field` child of the enum just like an entry is, but it
        // holds the delegate object — not an ordinal — and must not be
        // enumerated by values()/entries or ordinal synthesis.
        func isClassDelegationField(_ owner: SymbolID) -> Bool {
            delegatedInterfaces(forClass: owner).contains {
                classDelegationField(forClass: owner, interface: $0) == entrySymbol.id
            }
        }
        if let parent = parentSymbolIfKnown(for: entrySymbol.id) {
            guard let owner = symbol(parent),
                  owner.kind == .enumClass,
                  Array(entrySymbol.fqName.dropLast()) == owner.fqName,
                  !isClassDelegationField(parent)
            else {
                return nil
            }
            return parent
        }
        let ownerFQName = Array(entrySymbol.fqName.dropLast())
        return lookupAll(fqName: ownerFQName).first(where: { symbolID in
            symbol(symbolID)?.kind == .enumClass && !isClassDelegationField(symbolID)
        })
    }
}
