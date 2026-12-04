/// Kotlin/JVM value-class mangling uses the first five bytes of MD5.
enum JVMNameHash {
    static func suffix(_ text: String) -> String {
        requireLeanResult(LeanParser.jvmNameHashSuffix(utf8Bytes: Array(text.utf8)))
    }
}
