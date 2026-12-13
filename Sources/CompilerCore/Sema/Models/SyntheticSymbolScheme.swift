public enum SyntheticSymbolScheme {
    /// Synthetic symbols derive a stable `SymbolID` from an existing symbol
    /// (a property, function, or type-parameter). All kinds share a single
    /// interleaved band so that distinct `(kind, original)` pairs never collide,
    /// regardless of how large the real symbol space grows:
    ///
    ///     rawValue = -(bandBase + kindCount * original + kindIndex)
    ///
    /// The initial band occupies `(-1_000_000, -bandBase]`, clear of real
    /// symbols, `.invalid` (-1), and low-magnitude synthetic type parameters
    /// (`<= -1_000_000`, see `HeaderHelpers.syntheticTypeParameterBase`).
    ///
    /// Large compilations continue in a reserved overflow band. Keeping the
    /// first band preserves IDs for existing symbols and serialized artifacts.
    ///
    /// Originals are also allowed to be synthetic themselves — a reified type
    /// token is derived from a metadata type-parameter symbol, which is already
    /// negative. Those pairs get the same interleaved layout in a second band
    /// (`mirrorBandBase`) keyed by the original's magnitude, because negating a
    /// negative original would produce a *positive* rawValue aliasing a real
    /// symbol.
    ///
    /// An additive `offset - original` layout (previously used here) cannot stay
    /// collision-free: each kind's band grows downward with `original`, so two
    /// kinds whose offsets differ by less than the symbol count overlap. In
    /// particular a property's setter accessor collided with another property's
    /// getter accessor once symbol IDs exceeded the getter/setter offset gap.
    private static let bandBase: Int32 = 10000
    private static let kindCount: Int32 = 9
    /// Exclusive lower end of the band. Values at or below it belong to other
    /// synthetic families (type parameters, lambda parameters), so an original
    /// symbol large enough to push its derived symbols past this limit must not
    /// be encoded silently.
    private static let bandLimit: Int32 = 1_000_000

    private static let firstBandCapacity: Int32 = (bandLimit - bandBase) / kindCount
    private static let overflowBandBase: Int32 = 800_000_000
    private static let overflowBandLimit: Int32 = 900_000_000
    static let maxOriginalRawValue: Int32 = firstBandCapacity + (overflowBandLimit - overflowBandBase) / kindCount - 1

    /// Band for negative (already synthetic) originals. It starts far below
    /// every other synthetic family so the two bands cannot meet.
    private static let mirrorBandBase: Int32 = 1_000_000_000

    /// Band for receiver parameters derived from overflow-band originals.
    /// An overflow-band accessor's magnitude (800M-900M) cannot be mirrored
    /// within `Int32`, so receivers of those accessors occupy the free gap
    /// between the overflow band and the mirror band. Decoding recovers the
    /// accessor's own ID, keeping `receiverParameterOwner` intact.
    private static let accessorReceiverBandBase: Int32 = 900_000_000

    static let maxMirrorOriginalMagnitude: Int32 = (Int32.max - mirrorBandBase) / kindCount - 1

    private enum Kind: Int32 {
        case receiver = 0
        case getter = 1
        case setter = 2
        case typeToken = 3
        case mask = 4
        case stub = 5
        case delegateLambdaParameter0 = 6
        case delegateLambdaParameter1 = 7
        case delegateLambdaParameter2 = 8
    }

    private static let delegateLambdaParameterKinds: [Kind] = [
        .delegateLambdaParameter0, .delegateLambdaParameter1, .delegateLambdaParameter2
    ]

    private static func makeSymbol(kind: Kind, original: SymbolID) -> SymbolID {
        if let encoded = makeSymbolWithLean(kind: kind, original: original) {
            return encoded
        }
        return makeSymbolLegacy(kind: kind, original: original)
    }

    private static func makeSymbolWithLean(kind: Kind, original: SymbolID) -> SymbolID? {
        let raw = original.rawValue
        let sign = raw >= 0 ? 0 : 1
        let magnitude = raw >= 0 ? UInt64(raw) : Int64(raw).magnitude
        guard let encodedMagnitude = LeanParser.syntheticSymbolEncode(
            kind: Int(kind.rawValue),
            originalSign: sign,
            magnitude: magnitude
        ) else { return nil }
        return SymbolID(rawValue: -Int32(encodedMagnitude))
    }

    private static func decode(_ symbol: SymbolID) -> (kind: Kind, original: SymbolID)? {
        if let decoded = decodeWithLean(symbol) {
            return decoded
        }
        return decodeLegacy(symbol)
    }

    private static func decodeWithLean(_ symbol: SymbolID) -> (kind: Kind, original: SymbolID)? {
        let raw = symbol.rawValue
        let sign = raw < 0 ? 1 : 0
        let magnitude = raw < 0 ? Int64(raw).magnitude : UInt64(raw)
        guard let decoded = LeanParser.syntheticSymbolDecode(sign: sign, magnitude: magnitude),
              let kind = Kind(rawValue: Int32(decoded.kind))
        else { return nil }
        let signedMagnitude = decoded.originalSign == 0 ? decoded.magnitude : -decoded.magnitude
        return (kind, SymbolID(rawValue: Int32(signedMagnitude)))
    }

    private static func makeSymbolLegacy(kind: Kind, original: SymbolID) -> SymbolID {
        let raw = original.rawValue
        // Leaving a band would silently alias an unrelated symbol and miscompile
        // the call it names, so fail where the cause is still visible.
        if raw >= 0 {
            precondition(
                raw <= maxOriginalRawValue,
                "synthetic symbol band exhausted: original \(raw) exceeds \(maxOriginalRawValue)"
            )
            if raw < firstBandCapacity {
                return SymbolID(rawValue: -(bandBase + kindCount * raw + kind.rawValue))
            }
            return SymbolID(rawValue: -(overflowBandBase + kindCount * (raw - firstBandCapacity) + kind.rawValue))
        }
        let magnitude = Int64(raw).magnitude
        if kind == .receiver, magnitude >= UInt64(overflowBandBase), magnitude < UInt64(overflowBandLimit) {
            return SymbolID(rawValue: -(accessorReceiverBandBase + Int32(magnitude) - overflowBandBase))
        }
        precondition(
            magnitude <= UInt64(maxMirrorOriginalMagnitude),
            "synthetic symbol mirror band exhausted: original \(raw) exceeds \(maxMirrorOriginalMagnitude)"
        )
        return SymbolID(rawValue: -(mirrorBandBase + kindCount * Int32(magnitude) + kind.rawValue))
    }

    private static func decodeLegacy(_ symbol: SymbolID) -> (kind: Kind, original: SymbolID)? {
        let raw = symbol.rawValue
        if raw <= -accessorReceiverBandBase, raw > -mirrorBandBase {
            return (.receiver, SymbolID(rawValue: -(overflowBandBase + (-raw - accessorReceiverBandBase))))
        }
        let bandDescriptor: (base: Int32, sign: Int32, originalOffset: Int32)? = if raw <= -bandBase, raw > -bandLimit {
            (bandBase, 1, 0)
        } else if raw <= -overflowBandBase, raw > -overflowBandLimit {
            (overflowBandBase, 1, firstBandCapacity)
        } else if raw <= -mirrorBandBase, raw > Int32.min {
            (mirrorBandBase, -1, 0)
        } else {
            nil
        }
        guard let (base, sign, originalOffset) = bandDescriptor else {
            return nil
        }
        let index = -raw - base
        guard let kind = Kind(rawValue: index % kindCount) else {
            return nil
        }
        return (kind, SymbolID(rawValue: sign * (originalOffset + index / kindCount)))
    }

    static func defaultStubSymbol(for original: SymbolID) -> SymbolID {
        makeSymbol(kind: .stub, original: original)
    }

    static func defaultMaskSymbol(for original: SymbolID) -> SymbolID {
        makeSymbol(kind: .mask, original: original)
    }

    static func setterValueParameterSymbol(for propertySymbol: SymbolID) -> SymbolID {
        makeSymbol(kind: .mask, original: propertySymbol)
    }

    static func semaSetterValueSymbol(for propertySymbol: SymbolID) -> SymbolID {
        makeSymbol(kind: .stub, original: propertySymbol)
    }

    static func reifiedTypeTokenSymbol(for typeParameterSymbol: SymbolID) -> SymbolID {
        makeSymbol(kind: .typeToken, original: typeParameterSymbol)
    }

    /// Separate reserved band; all existing synthetic IDs retain their encoding.
    /// The slot accompanies, rather than replaces, the reified class token and
    /// carries the substituted type's materialized `KType` box — the runtime
    /// still derives `__kk_array_component_type` descriptors from it for array
    /// allocation, while `typeOf<T>` reads it directly (KUU-4022). The sign bit
    /// keeps real and imported type parameters distinct.
    static func reifiedKTypeSymbol(for typeParameterSymbol: SymbolID) -> SymbolID {
        let original = Int64(typeParameterSymbol.rawValue)
        let magnitude = original.magnitude
        precondition(magnitude < 100_000_000, "reified component symbol band exhausted")
        let offset = Int64(magnitude) * 2 + (original < 0 ? 1 : 0)
        return SymbolID(rawValue: Int32(-(600_000_000 + offset)))
    }

    static func receiverParameterSymbol(for functionSymbol: SymbolID) -> SymbolID {
        makeSymbol(kind: .receiver, original: functionSymbol)
    }

    static func receiverParameterOwner(for symbol: SymbolID) -> SymbolID? {
        guard let (kind, original) = decode(symbol), kind == .receiver else { return nil }
        return original
    }

    /// Base of the band holding one symbol per receiver-bearing lambda literal.
    /// It sits far below every other synthetic family (the lambda parameter /
    /// capture bands around -1_000_000 / -2_000_000, the `.kklib` invoke band at
    /// -42_000_000) and above the mirror band, so it can never alias them.
    private static let lambdaReceiverBandBase: Int64 = 300_000_000

    /// Symbol naming the receiver of a lambda-with-receiver literal
    /// (`StringBuilder.() -> Unit`), keyed by the lambda expression. Sema binds
    /// the lambda's `this` / `this@callee` references to it and KIR registers
    /// the lambda's receiver value under it, so a nested lambda can capture an
    /// *outer* lambda's receiver instead of reading its own.
    ///
    /// Distinct from `LambdaLowerer.syntheticLambdaParamSymbol`, whose offset 0
    /// means "first lowered parameter" (the receiver only when the lambda takes
    /// an explicit receiver parameter).
    static func lambdaReceiverSymbol(for lambdaExprID: ExprID) -> SymbolID {
        let raw = -(lambdaReceiverBandBase + Int64(lambdaExprID.rawValue))
        return SymbolID(rawValue: Int32(clamping: raw))
    }

    /// Symbol for the `index`-th synthetic parameter of a stdlib delegate
    /// factory's trailing lambda (`property`/`old`/`new` for
    /// `Delegates.observable`/`vetoable`; unused for `lazy`, which has none).
    /// Shared between Sema (`typeCheckDelegate`, which binds these names as
    /// locals so bare references elsewhere in the body -- including to other
    /// outer instance fields, BUG-170 -- get resolved at all) and KIR lowering
    /// (`lowerDelegateLambdaBody`, which allocates the actual KIR parameters):
    /// both sides must compute the identical symbol for a binding made by one
    /// to be visible to the other.
    static func delegateLambdaParameterSymbol(
        for propertySymbol: SymbolID,
        at index: Int
    ) -> SymbolID {
        precondition(
            delegateLambdaParameterKinds.indices.contains(index),
            "delegate callback lambdas take at most \(delegateLambdaParameterKinds.count) parameters, got index \(index)"
        )
        return makeSymbol(kind: delegateLambdaParameterKinds[index], original: propertySymbol)
    }

    static func propertyGetterAccessorSymbol(for propertySymbol: SymbolID) -> SymbolID {
        makeSymbol(kind: .getter, original: propertySymbol)
    }

    public static func propertyOwnerOfGetterAccessor(_ symbol: SymbolID) -> SymbolID? {
        guard let (kind, original) = decode(symbol), kind == .getter else { return nil }
        return original
    }

    static func propertySetterAccessorSymbol(for propertySymbol: SymbolID) -> SymbolID {
        makeSymbol(kind: .setter, original: propertySymbol)
    }

    static func propertyAccessorSymbol(
        for propertySymbol: SymbolID,
        kind: PropertyAccessorKind
    ) -> SymbolID {
        switch kind {
        case .getter:
            propertyGetterAccessorSymbol(for: propertySymbol)
        case .setter:
            propertySetterAccessorSymbol(for: propertySymbol)
        }
    }

    static func isLikelySyntheticPropertyAccessor(_ symbol: SymbolID) -> Bool {
        switch decode(symbol)?.kind {
        case .getter, .setter:
            true
        default:
            false
        }
    }

    public static func isLikelySyntheticSetterAccessor(_ symbol: SymbolID) -> Bool {
        decode(symbol)?.kind == .setter
    }

    static func isSyntheticCallTarget(_ symbol: SymbolID) -> Bool {
        switch decode(symbol)?.kind {
        case .getter, .setter, .stub:
            true
        default:
            false
        }
    }

    static func originalPropertySymbolFromAccessor(_ accessor: SymbolID) -> SymbolID {
        decode(accessor)?.original ?? .invalid
    }

    public static func originalPropertySymbolFromSetterAccessor(_ setterAccessor: SymbolID) -> SymbolID {
        originalPropertySymbolFromAccessor(setterAccessor)
    }

    /// Reverse of `propertyGetterAccessorSymbol(for:)`/`propertySetterAccessorSymbol(for:)`:
    /// recovers the original property symbol and which accessor kind `accessor`
    /// encodes, or `nil` if `accessor` is not a synthetic property accessor
    /// symbol at all (e.g. a real method symbol sharing the same `vtableSlots`
    /// dictionary). Used by property-accessor vtable registration, which must
    /// tell property entries apart from method entries in that shared dictionary.
    static func decodedPropertyAccessor(_ accessor: SymbolID) -> (property: SymbolID, kind: PropertyAccessorKind)? {
        guard let (kind, original) = decode(accessor) else { return nil }
        switch kind {
        case .getter: return (original, .getter)
        case .setter: return (original, .setter)
        default: return nil
        }
    }

}
