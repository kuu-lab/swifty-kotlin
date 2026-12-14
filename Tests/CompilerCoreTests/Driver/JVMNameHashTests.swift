#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMNameHashTests {
    @Test(arguments: [
        (String(repeating: "a", count: 55), "7xdytt8"),
        (String(repeating: "a", count: 56), "OwyKxwM"),
        (String(repeating: "a", count: 63), "sGUh85E"),
        (String(repeating: "a", count: 64), "AUhC1IA"),
        ("é☃𐍈", "zmFwqPc"),
        ("", "1B2M2Y8"),
        ("abc", "kAFQmDw"),
    ])
    func suffixMatchesIndependentMD5Vectors(input: String, expected: String) {
        #expect(JVMNameHash.suffix(input) == expected)
    }
}
#endif
