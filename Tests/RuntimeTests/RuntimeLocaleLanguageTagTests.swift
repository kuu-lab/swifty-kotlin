#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeLocaleLanguageTagTests {
    @Test
    func countryOnlyLocaleLanguageTagsUseUndAndValidASCIIRegions() {
        let cases: [(String, String, String)] = [
            ("", "", "und"), ("us", "US", "und-US"), ("419", "419", "und-419"),
            ("JPN", "JPN", "und"), ("A1", "A1", "und"), ("日本", "日本", "und"),
            ("ß", "ß", "und"), ("Åé", "Åé", "und"),
        ]
        for (source, country, tag) in cases {
            let raw = RuntimeTests.makeLocale(language: "", country: source)
            #expect(runtimeStringBox(fromRaw: __kk_locale_get_language(raw))?.value == "")
            #expect(runtimeStringBox(fromRaw: __kk_locale_get_country(raw))?.value == country)
            #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(raw))?.value == tag)
        }
        let rootTag = __kk_locale_for_language_tag(runtimeMakeStringRaw(""))
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(rootTag))?.value == "und")
        let control = RuntimeTests.makeLocale(language: "ja", country: "jp")
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(control))?.value == "ja-JP")
    }
}
#endif
