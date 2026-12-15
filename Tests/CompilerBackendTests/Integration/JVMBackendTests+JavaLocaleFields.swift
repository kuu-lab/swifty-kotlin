#if canImport(Testing)
import Testing

extension JVMBackendTests {
    @Test
    func javaLocaleExposesEnglishAndJapaneseFields() throws {
        try assertJVMOutput(
            """
                            import java.util.Locale
                            fun main() {
                                println(Locale.ENGLISH.language)
                                println(Locale.JAPANESE.language)
                                println(Locale.JAPAN.language)
                            }
                            """,
            expected: "en\nja\nja\n",
            moduleName: "M22",
            inputName: "Main.kt",
            classpath: [],
            mainClass: "MainKt",
useJarLauncher: false,
                        javaOptions: ["-Xverify:all"]
        )
    }
}
#endif
