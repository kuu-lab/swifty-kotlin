/// Kotlin/JVM value-class mangling uses the first five bytes of MD5.
enum JVMNameHash {
    static func suffix(_ text: String) -> String {
        requireLeanResult(LeanParser.jvmNameHashSuffix(utf8Bytes: Array(text.utf8)))
    }

    static func javaStringHash(_ text: String) -> Int32 {
        var hash: Int32 = 0
        for unit in text.utf16 {
            hash = hash &* 31 &+ Int32(unit)
        }
        return hash
    }
}
