#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct SyntheticSymbolSchemeTests {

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

    /// A property setter accessor must never alias a *different* property's
    /// getter accessor. Regression for the additive `offset - symbol` layout,
    /// where `setter(P)` collided with `getter(P + gap)` once symbol IDs grew
    /// past the getter/setter offset gap, causing a top-level backing-field
    /// getter to be lowered as an unrelated accessor at codegen time.
    @Test
    func setterAndGetterAccessorsNeverCollideAcrossProperties() {
        var seen: [SymbolID: String] = [:]
        for raw in Int32(0)...5000 {
            let property = SymbolID(rawValue: raw)
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)

            #expect(getter != setter)
            for (symbol, label) in [(getter, "getter"), (setter, "setter")] {
                if let previous = seen[symbol] {
                    Issue.record("\(label)(\(raw)) aliases \(previous) at \(symbol)")
                }
                seen[symbol] = "\(label)(\(raw))"
            }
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
        let last = SymbolID(rawValue: SyntheticSymbolScheme.maxOriginalRawValue)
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
    /// Lean migration: exact positive/negative encodings and both ends of the
    /// special accessor-receiver band round-trip through the public owners.
    @Test
    func leanMigrationRoundTripsBoundaryAndMirrorBands() {
        let firstProperty = SymbolID(rawValue: 0)
        #expect(SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: firstProperty).rawValue == -10_001)
        #expect(SyntheticSymbolScheme.propertySetterAccessorSymbol(for: firstProperty).rawValue == -10_002)

        let lastProperty = SymbolID(rawValue: SyntheticSymbolScheme.maxOriginalRawValue)
        let lastGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: lastProperty)
        #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(lastGetter) == lastProperty)

        let mirrorOriginal = SymbolID(rawValue: -1_000_000)
        let mirrorReceiver = SyntheticSymbolScheme.receiverParameterSymbol(for: mirrorOriginal)
        #expect(mirrorReceiver.rawValue == -1_009_000_000)
        #expect(SyntheticSymbolScheme.receiverParameterOwner(for: mirrorReceiver) == mirrorOriginal)

        for accessorOriginal in [SymbolID(rawValue: 110_000), lastProperty] {
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: accessorOriginal)
            let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: getter)
            #expect(SyntheticSymbolScheme.receiverParameterOwner(for: receiver) == getter)
        }
    }

    /// Real symbols, `.invalid`, the exclusive end of the first band, and the
    /// accessor-receiver band are not getter accessors.
    @Test
    func leanMigrationRejectsReservedAndOutsideBands() {
        for raw in [Int32(0), 1, -1, -1_000_000, -900_000_000] {
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(SymbolID(rawValue: raw)) == nil)
        }
    }

}
#endif
