#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("Driver.MavenVersionLeanParity")
struct MavenVersionLeanParityTests {
    @Test
    func unicodeTokenEncodingBoundariesAreCanonical() {
        #expect(MavenVersion.encode("1-É") == MavenVersion.encode("1-e\u{301}"))
        #expect(MavenVersion.encode("1-Ä") == MavenVersion.encode("1-a\u{308}"))
        #expect(MavenVersion.encode("1-İ") == MavenVersion.encode("1-i\u{307}"))
        #expect(MavenVersion.encode("1-ﬁ") != MavenVersion.encode("1-fi"))
        #expect(MavenVersion.encode("1️⃣").first != 0)
        #expect(MavenVersion.encode("") == [])
        #expect(MavenVersion.encode(".-_+") == [])
    }
}
#endif
