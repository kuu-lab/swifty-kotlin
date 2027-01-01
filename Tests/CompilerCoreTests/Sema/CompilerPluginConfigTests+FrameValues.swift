@testable import CompilerCore
import Testing

extension CompilerPluginConfigTests {
    @Test
    func optionFramesUseUTF8LengthsWithoutNormalizingValues() {
        let values = ["日本語", "e\u{301}", "é", "a\u{0}b", "", "🦊:value=1"]
        let config = CompilerPluginConfig.parse(frontendFlags: values.map { "plugin:example:key=" + $0 })
        let decoded = config.optionValues(for: "example", key: "key")
        #expect(decoded.map { Array($0.utf8) } == values.map { Array($0.utf8) })
    }
}
