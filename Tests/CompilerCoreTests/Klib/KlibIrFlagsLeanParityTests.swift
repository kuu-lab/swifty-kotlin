@testable import CompilerCore
import Testing

struct KlibIrFlagsLeanParityTests {
    private struct Snapshot: Equatable {
        let visibility: Int
        let modality: Int
        let classKind: Int
        let memberKind: Int
        let typeParameterVariance: Int
        let booleans: [String: Bool]
    }

    private struct LegacyFlags {
        let raw: UInt64

        var visibility: Int { KlibVisibility(rawValue: field(1, width: 3))?.rawValue ?? KlibVisibility.public.rawValue }
        var modality: Int { KlibModality(rawValue: field(4, width: 2))?.rawValue ?? KlibModality.final.rawValue }
        var classKind: Int { KlibClassKind(rawValue: field(6, width: 3))?.rawValue ?? KlibClassKind.class.rawValue }
        var memberKind: Int { KlibMemberKind(rawValue: field(6, width: 2))?.rawValue ?? KlibMemberKind.declaration.rawValue }
        var typeParameterVariance: Int { KlibVariance(rawValue: field(1, width: 2))?.rawValue ?? KlibVariance.invariant.rawValue }

        func bit(_ index: Int) -> Bool {
            (raw >> index) & 1 == 1
        }

        func field(_ offset: Int, width: Int) -> Int {
            Int((raw >> offset) & ((1 << width) - 1))
        }
    }

    @Test
    func visibilityCoversEveryValueAndInvalidFallbacks() {
        let expectations: [(UInt64, KlibVisibility)] = [
            (0, .internal),
            (1, .private),
            (2, .protected),
            (3, .public),
            (4, .privateToThis),
            (5, .local),
        ]
        for (encoding, expected) in expectations {
            let flags = KlibIrFlags(raw: encoding << 1)
            #expect(flags.visibility.rawValue == expected.rawValue)
            expectParity((encoding << 1) | (1 << 20) | 1)
        }
        for encoding in UInt64(6) ... 7 {
            let flags = KlibIrFlags(raw: encoding << 1)
            #expect(flags.visibility.rawValue == KlibVisibility.public.rawValue)
            expectParity((encoding << 1) | (1 << 20) | 1)
        }
    }

    @Test
    func modalityCoversEveryValue() {
        let expectations: [(UInt64, KlibModality)] = [
            (0, .final),
            (1, .open),
            (2, .abstract),
            (3, .sealed),
        ]
        for (encoding, expected) in expectations {
            let flags = KlibIrFlags(raw: encoding << 4)
            #expect(flags.modality.rawValue == expected.rawValue)
            expectParity((encoding << 4) | (1 << 20) | 1)
        }
    }

    @Test
    func classKindCoversEveryValueAndInvalidFallback() {
        let expectations: [(UInt64, KlibClassKind)] = [
            (0, .class),
            (1, .interface),
            (2, .enumClass),
            (3, .enumEntry),
            (4, .annotationClass),
            (5, .object),
            (6, .companionObject),
        ]
        for (encoding, expected) in expectations {
            let flags = KlibIrFlags(raw: encoding << 6)
            #expect(flags.classKind.rawValue == expected.rawValue)
            expectParity((encoding << 6) | (1 << 20) | 1)
        }
        let invalid = KlibIrFlags(raw: 7 << 6)
        #expect(invalid.classKind.rawValue == KlibClassKind.class.rawValue)
        expectParity((7 << 6) | (1 << 20) | 1)
    }

    @Test
    func memberKindCoversEveryValue() {
        let expectations: [(UInt64, KlibMemberKind)] = [
            (0, .declaration),
            (1, .fakeOverride),
            (2, .delegation),
            (3, .synthesized),
        ]
        for (encoding, expected) in expectations {
            let flags = KlibIrFlags(raw: encoding << 6)
            #expect(flags.memberKind.rawValue == expected.rawValue)
            expectParity((encoding << 6) | (1 << 20) | 1)
        }
    }

    @Test
    func typeParameterVarianceCoversEveryValueAndInvalidFallback() {
        let expectations: [(UInt64, KlibVariance)] = [
            (0, .in),
            (1, .out),
            (2, .invariant),
        ]
        for (encoding, expected) in expectations {
            let flags = KlibIrFlags(raw: encoding << 1)
            #expect(flags.typeParameterVariance.rawValue == expected.rawValue)
            expectParity((encoding << 1) | (1 << 20) | 1)
        }
        let invalid = KlibIrFlags(raw: 3 << 1)
        #expect(invalid.typeParameterVariance.rawValue == KlibVariance.invariant.rawValue)
        expectParity((3 << 1) | (1 << 20) | 1)
    }

    @Test
    func booleanBitsAreIsolatedAndMatchLegacy() {
        for index in [1, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16] {
            expectParity(1 << UInt64(index))
            var neighbors: UInt64 = 0
            if index > 0 { neighbors |= 1 << UInt64(index - 1) }
            neighbors |= 1 << UInt64(index + 1)
            expectParity(neighbors)
        }

        let bit10 = KlibIrFlags(raw: 1 << 10)
        #expect(bit10.isData)
        #expect(bit10.isInline)
        #expect(!bit10.isInfix)
        #expect(!bit10.isTailrec)

        let bit15 = KlibIrFlags(raw: 1 << 15)
        #expect(bit15.hasNonStableParameterNames)
        #expect(bit15.isPrimaryConstructor)
        #expect(!bit15.isExpectProperty)

        let bit8 = KlibIrFlags(raw: 1 << 8)
        #expect(bit8.isOperator)
        #expect(bit8.isVar)
        #expect(bit8.isInlineAccessor)
        #expect(!bit8.isInfix)

        let bit16 = KlibIrFlags(raw: 1 << 16)
        #expect(bit16.isExpectProperty)
        #expect(!bit16.hasNonStableParameterNames)
    }

    @Test
    func matchesLegacyAcrossSeededValues() {
        var state = UInt64(0x9E37_79B9_7F4A_7C15)
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        for _ in 0 ..< 256 {
            expectParity(next())
        }
    }

    private func expectParity(_ raw: UInt64) {
        #expect(snapshot(KlibIrFlags(raw: raw)) == legacySnapshot(raw: raw), "raw: \(raw)")
    }

    private func snapshot(_ flags: KlibIrFlags) -> Snapshot {
        Snapshot(
            visibility: flags.visibility.rawValue,
            modality: flags.modality.rawValue,
            classKind: flags.classKind.rawValue,
            memberKind: flags.memberKind.rawValue,
            typeParameterVariance: flags.typeParameterVariance.rawValue,
            booleans: [
                "isData": flags.isData,
                "isExpectClass": flags.isExpectClass,
                "isValueClass": flags.isValueClass,
                "isFunInterface": flags.isFunInterface,
                "isOperator": flags.isOperator,
                "isInfix": flags.isInfix,
                "isInline": flags.isInline,
                "isTailrec": flags.isTailrec,
                "isExternalFunction": flags.isExternalFunction,
                "isSuspend": flags.isSuspend,
                "isExpectFunction": flags.isExpectFunction,
                "hasNonStableParameterNames": flags.hasNonStableParameterNames,
                "isPrimaryConstructor": flags.isPrimaryConstructor,
                "isVar": flags.isVar,
                "isConst": flags.isConst,
                "isExpectProperty": flags.isExpectProperty,
                "isInlineAccessor": flags.isInlineAccessor,
                "isReified": flags.isReified,
                "isActual": flags.isActual,
                "isFinalField": flags.isFinalField,
                "isStaticField": flags.isStaticField,
                "isFakeOverrideField": flags.isFakeOverrideField,
                "isLocalVar": flags.isLocalVar,
            ]
        )
    }

    private func legacySnapshot(raw: UInt64) -> Snapshot {
        let flags = LegacyFlags(raw: raw)
        return Snapshot(
            visibility: flags.visibility,
            modality: flags.modality,
            classKind: flags.classKind,
            memberKind: flags.memberKind,
            typeParameterVariance: flags.typeParameterVariance,
            booleans: [
                "isData": flags.bit(10),
                "isExpectClass": flags.bit(12),
                "isValueClass": flags.bit(13),
                "isFunInterface": flags.bit(14),
                "isOperator": flags.bit(8),
                "isInfix": flags.bit(9),
                "isInline": flags.bit(10),
                "isTailrec": flags.bit(11),
                "isExternalFunction": flags.bit(12),
                "isSuspend": flags.bit(13),
                "isExpectFunction": flags.bit(14),
                "hasNonStableParameterNames": flags.bit(15),
                "isPrimaryConstructor": flags.bit(15),
                "isVar": flags.bit(8),
                "isConst": flags.bit(11),
                "isExpectProperty": flags.bit(16),
                "isInlineAccessor": flags.bit(8),
                "isReified": flags.bit(3),
                "isActual": flags.bit(4),
                "isFinalField": flags.bit(4),
                "isStaticField": flags.bit(6),
                "isFakeOverrideField": flags.bit(7),
                "isLocalVar": flags.bit(1),
            ]
        )
    }
}
