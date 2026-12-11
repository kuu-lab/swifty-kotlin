@testable import CompilerCore
import Testing

struct KlibIrFlagsLeanParityTests {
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
        }
        for encoding in UInt64(6) ... 7 {
            let flags = KlibIrFlags(raw: encoding << 1)
            #expect(flags.visibility.rawValue == KlibVisibility.public.rawValue)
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
        }
        let invalid = KlibIrFlags(raw: 7 << 6)
        #expect(invalid.classKind.rawValue == KlibClassKind.class.rawValue)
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
        }
        let invalid = KlibIrFlags(raw: 3 << 1)
        #expect(invalid.typeParameterVariance.rawValue == KlibVariance.invariant.rawValue)
    }
}
