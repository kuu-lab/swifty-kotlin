@testable import CompilerCore
import Testing

struct KlibIrFlagsLeanParityTests {
    @Test
    func visibilityDecodesThroughLean() {
        let flags = KlibIrFlags(raw: 4 << 1)
        #expect(flags.visibility.rawValue == KlibVisibility.privateToThis.rawValue)
    }
}
