#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func javaLocaleMethodsAndCompanionFormattingMatchKotlinc() throws {
        let source = """
        import java.util.Locale

        fun chooseLocale(): Locale {
            println("locale")
            return Locale.US
        }

        fun chooseFormat(): String {
            println("format")
            return "%,.2f %s"
        }

        fun chooseSuffix(values: Array<Any?>): String {
            println("suffix")
            values[0] = 0.0
            return "ok"
        }

        fun main() {
            val japanese = Locale.forLanguageTag("ja-JP")
            println(japanese.toLanguageTag())
            println(japanese.getLanguage())
            println(japanese.getCountry())
            println(japanese.language)
            println(japanese.country)
            println(Locale.US.getDisplayName(Locale.ENGLISH))
            val args = arrayOf<Any?>(1234.5)
            println(String.format(chooseLocale(), chooseFormat(), *args, chooseSuffix(args)))
            println(String.format("%s:%d", "plain", 2))
        }
        """
        let expected = "ja-JP\nja\nJP\nja\nJP\nEnglish (United States)\nlocale\nformat\nsuffix\n1,234.50 ok\nplain:2\n"
        try runRuntimeParity(source, expected: expected)
    }
}
#endif
