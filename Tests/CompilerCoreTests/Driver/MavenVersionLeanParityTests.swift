#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("Driver.MavenVersionLeanParity")
struct MavenVersionLeanParityTests {
    @Test
    func unicodeTokenEncodingBoundariesAreCanonical() {
        #expect(MavenVersion.encode("1-ﬁ") != MavenVersion.encode("1-fi"))
    }
}
#endif
