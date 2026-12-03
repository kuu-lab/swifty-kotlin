import Testing
@testable import CompilerCore

@Suite("IntroducedAt version comparison Lean migration")
struct IntroducedAtVersionLeanMigrationTests {
    private func ordering(_ left: String, _ right: String) throws -> Int {
        try #require(LeanParser.introducedAtVersionOrdering(left, right))
    }

    @Test("Equivalent spellings normalize to the same rank")
    func equivalentSpellings() throws {
        #expect(try ordering("1rc1", "1cr1") == 0)
        #expect(try ordering("1a", "1alpha") == 0)
        #expect(try ordering("1b", "1beta") == 0)
        #expect(try ordering("1m", "1milestone") == 0)
        #expect(try ordering("1ga", "1final") == 0)
        #expect(try ordering("1release", "1ga") == 0)
        #expect(try ordering("1.0", "1.0.0") == 0)
    }

    @Test("Numeric comparison uses lengths and digits without fixed-width conversion")
    func numericLengths() throws {
        #expect(try ordering("0000000000000000000000000000000000000002", "10") == -1)
        #expect(try ordering("0000000000000000000000000000000000000002", "2") == 0)
        #expect(try ordering("9999999999999999999999999999999999999999", "10000000000000000000000000000000000000000") == -1)
    }

    @Test("Unknown qualifiers use snapshot rank then lexical order")
    func unknownQualifiers() throws {
        #expect(try ordering("1zz", "1") == -1)
        #expect(try ordering("1snapshot", "1zz") == -1)
        #expect(try ordering("1zz", "1snapshot") == 1)
        #expect(try ordering("1sp", "1") == 1)
    }

    @Test("Release candidates sort before final releases")
    func releaseOrdering() throws {
        #expect(try ordering("1rc1", "1ga") == -1)
        #expect(try ordering("1beta", "1rc1") == -1)
        #expect(try ordering("1rc1", "1beta") == 1)
    }

    @Test("Non-ASCII input falls back to the compatibility implementation")
    func nonASCIIInputIsNotClaimedByLean() {
        #expect(LeanParser.introducedAtVersionOrdering("１", "1") == nil)
    }
}
