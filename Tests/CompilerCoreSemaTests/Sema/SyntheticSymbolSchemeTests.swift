@testable import CompilerCore
import Testing

@Suite
struct SyntheticSymbolSchemeTests {
    /// Last original in the persisted positive-symbol encoding.
    private static let lastEncodableOriginal: Int32 = 11_221_110

    @Test
    func leanMigrationRoundTripsBoundaryAndMirrorBands() {
        let firstProperty = SymbolID(rawValue: 0)
        #expect(SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: firstProperty).rawValue == -10_001)
        #expect(SyntheticSymbolScheme.propertySetterAccessorSymbol(for: firstProperty).rawValue == -10_002)

        let lastProperty = SymbolID(rawValue: Self.lastEncodableOriginal)
        let lastGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: lastProperty)
        #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(lastGetter) == lastProperty)

        let mirrorOriginal = SymbolID(rawValue: -1_000_000)
        let mirrorReceiver = SyntheticSymbolScheme.receiverParameterSymbol(for: mirrorOriginal)
        #expect(mirrorReceiver.rawValue == -1_009_000_000)
        #expect(SyntheticSymbolScheme.receiverParameterOwner(for: mirrorReceiver) == mirrorOriginal)
        let mirrorGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: mirrorOriginal)
        let mirrorSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: mirrorOriginal)
        #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(mirrorGetter))
        #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(mirrorSetter))
        #expect(SyntheticSymbolScheme.decodedPropertyAccessor(mirrorGetter)?.property == mirrorOriginal)
        #expect(SyntheticSymbolScheme.decodedPropertyAccessor(mirrorGetter)?.kind == .getter)
        #expect(SyntheticSymbolScheme.decodedPropertyAccessor(mirrorSetter)?.property == mirrorOriginal)
        #expect(SyntheticSymbolScheme.decodedPropertyAccessor(mirrorSetter)?.kind == .setter)

        for accessorOriginal in [SymbolID(rawValue: 110_000), lastProperty] {
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: accessorOriginal)
            let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: getter)
            #expect(SyntheticSymbolScheme.receiverParameterOwner(for: receiver) == getter)
        }
    }

    @Test(arguments: [
        (Int32(0), Int32(-600_000_000)),
        (1, -600_000_002),
        (-1, -600_000_003),
        (99_999_999, -799_999_998),
        (-99_999_999, -799_999_999),
    ])
    func reifiedKTypeKeepsReservedBand(raw: Int32, expected: Int32) {
        let encoded = SyntheticSymbolScheme.reifiedKTypeSymbol(for: SymbolID(rawValue: raw))
        #expect(encoded.rawValue == expected)
        #expect(SyntheticSymbolScheme.decodedPropertyAccessor(encoded) == nil)
    }

    @Test(arguments: [
        (Int32(0), Int32(-300_000_000)),
        (1, -300_000_001),
        (-1, -299_999_999),
        (-300_000_000, 0),
        (.min, 1_847_483_648),
        (1_847_483_647, -2_147_483_647),
        (1_847_483_648, .min),
        (.max, .min),
    ])
    func lambdaReceiverKeepsSignedClamping(raw: Int32, expected: Int32) {
        #expect(SyntheticSymbolScheme.lambdaReceiverSymbol(for: ExprID(rawValue: raw)).rawValue == expected)
    }

    /// Real symbols, `.invalid`, the exclusive end of the first band, and the
    /// accessor-receiver band are not getter accessors.
    @Test
    func leanMigrationRejectsReservedAndOutsideBands() {
        for raw in [Int32.min, Int32.min + 1, Int32(0), 1, Int32.max, -1, -1_000_000, -900_000_000] {
            let symbol = SymbolID(rawValue: raw)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(symbol) == nil)
            #expect(!SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(symbol))
            #expect(SyntheticSymbolScheme.decodedPropertyAccessor(symbol) == nil)
        }
    }

    /// `propertyOwnerOfGetterAccessor` inverts the getter encoding and rejects
    /// every other synthetic kind and every real symbol.
    @Test
    func propertyOwnerOfGetterAccessorRoundTripsOnlyGetters() {
        for raw in [Int32(0), 1, 7, 4999, 100_000, 109_999, 110_000, 110_990] {
            let property = SymbolID(rawValue: raw)
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(getter) == property)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(setter) == nil)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(property) == nil)
        }
    }

    /// All synthetic kinds derived from the same original symbol must be
    /// distinct, and a setter accessor must round-trip back to its property.
    @Test
    func syntheticKindsAreMutuallyDistinctAndSetterRoundTrips() {
        for raw in [Int32(1), 90, 8251, 9251] {
            let symbol = SymbolID(rawValue: raw)
            let derived = [
                SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: symbol),
                SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol),
                SyntheticSymbolScheme.receiverParameterSymbol(for: symbol),
                SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: symbol),
                SyntheticSymbolScheme.defaultMaskSymbol(for: symbol),
                SyntheticSymbolScheme.defaultStubSymbol(for: symbol),
            ]
            #expect(Set(derived).count == derived.count)
            for (index, encoded) in derived.enumerated() {
                #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(encoded) == (index < 2))
                let decoded = SyntheticSymbolScheme.decodedPropertyAccessor(encoded)
                #expect(decoded?.property == (index < 2 ? symbol : nil))
                if index < 2 {
                    #expect(decoded?.kind == (index == 0 ? .getter : .setter))
                } else {
                    #expect(decoded == nil)
                }
            }

            let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol)
            #expect(SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(setter))
            #expect(SyntheticSymbolScheme.originalPropertySymbolFromSetterAccessor(setter) == symbol)

            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: symbol)
            #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(getter))
            #expect(!SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(getter))
        }
    }

    /// Symbols derived from the largest encodable original must still decode as
    /// accessors: leaving the band aliases the synthetic type-parameter and
    /// lambda-parameter families, which reintroduces the wrong-callee
    /// miscompile the interleaved layout was introduced to remove.
    @Test
    func bandStaysCollisionFreeAtItsCapacityLimit() {
        let last = SymbolID(rawValue: Self.lastEncodableOriginal)
        let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: last)
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: last)

        #expect(SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(setter))
        #expect(SyntheticSymbolScheme.originalPropertySymbolFromSetterAccessor(setter) == last)
        #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(getter))
        #expect(!SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(getter))
    }

    /// A reified type token is derived from a metadata type-parameter symbol,
    /// which is itself negative. Such originals must stay in the negative
    /// symbol space instead of wrapping into the positive range, where they
    /// would alias a real symbol.
    @Test
    func syntheticOriginalsStayInTheNegativeSymbolSpace() {
        var seen: Set<SymbolID> = []
        for index in Int32(0)...2000 {
            // Mirrors HeaderHelpers.syntheticTypeParameterBase - index.
            let typeParameter = SymbolID(rawValue: -1_000_000 - index)
            let token = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameter)

            #expect(token.rawValue < 0)
            #expect(!SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(token))
            #expect(seen.insert(token).inserted, "token(\(typeParameter.rawValue)) aliases another token")

            // Real-symbol tokens must not land on synthetic-symbol tokens.
            #expect(SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: SymbolID(rawValue: index)) != token)
        }
    }
}
