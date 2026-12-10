#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension MavenDependencyResolverTests {
    @Test(arguments: [
        "", "g", "g:a", ":a:v", "g::v", "g:a:", "g:a:v:x",
        "/g:a:v", "g:/a:v", "g:a:v/", "g:v\u{301}:a",
        ":\u{301}:a:v", "g:a:\u{301}:v", "g\u{0600}::a:v",
        "/\u{301}:a:v", "g:\u{0600}/:v", "g:a:/\u{FE0F}",
        "\u{0600}/g:a:v", "g:a:v\u{0600}/", "g:a\u{0600}/b:v", "g:\u{0600}/\u{301}:v",
        "g:\u{0000}:v", "組:👩🏽‍💻:e\u{301}", " g : a : v ", "g:\\:v",
    ])
    func coordinateParsingMatchesLegacySwift(text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let parsed = MavenCoordinate(parsing: text)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && !$0.contains("/") }) else {
            #expect(parsed == nil)
            return
        }
        #expect(parsed.map { Array($0.module.group.utf8) } == Array(parts[0].utf8))
        #expect(parsed.map { Array($0.module.artifact.utf8) } == Array(parts[1].utf8))
        #expect(parsed.map { Array($0.version.utf8) } == Array(parts[2].utf8))
    }
}
#endif
