import Testing

extension BundledStdlibExecutionTests {

    @Test
    func testIndexedStringCompoundAssignConvertsArbitraryRHS() throws {
        try compileAndRunKotlin(
            """
            class Item { override fun toString(): String = "item" }
            class NullableHolder(var text: String?)
            fun fromBody(): String { do { return "body" } while ("${throw IllegalStateException("bad")}" == "x") }
            fun main() {
                val strings = arrayOf("a")
                strings[0] += 2; strings[0] += true; strings[0] += Item()
                println(strings[0])
                val nullable = arrayOf<String?>(null)
                nullable[0] += 3; println(nullable[0])
                val list = mutableListOf("l"); list[0] += false; println(list[0])
                val map = mutableMapOf(1 to "m"); map[1] += 4; map[2] += 5
                println(map[1]); println(map[2]); println(fromBody())
                var text: String? = null; text += 42
                val normalized: String = text; println(normalized)
                val holder = NullableHolder(null); holder.text += true; println(holder.text)
            }
            """,
            expectedOutput: "a2trueitem\nnull3\nlfalse\nm4\nnull5\nbody\nnull42\nnulltrue\n"
        )
    }

}

extension BundledStdlibExecutionTests {
    @Test
    func testMessageDigestIsEqualComparisonContract() throws {
        try compileAndRunKotlin(
            """
            import java.security.MessageDigest

            fun main() {
                val digest = MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())
                val copy = digest.copyOf()
                val differentFirst = digest.copyOf()
                differentFirst[0] = (differentFirst[0] + 1).toByte()
                val differentLast = digest.copyOf()
                differentLast[15] = (differentLast[15] + 1).toByte()
                val shorter = digest.copyOfRange(0, 15)
                val longer = digest + byteArrayOf(0)

                println(MessageDigest.isEqual(digest, copy))
                println(MessageDigest.isEqual(digest, digest))
                println(MessageDigest.isEqual(digest, differentFirst))
                println(MessageDigest.isEqual(digest, differentLast))
                println(MessageDigest.isEqual(digest, shorter))
                println(MessageDigest.isEqual(digest, longer))
                println(MessageDigest.isEqual(null, null))
                println(MessageDigest.isEqual(digest, null))
                println(MessageDigest.isEqual(null, digest))
                println(MessageDigest.isEqual(ByteArray(0), ByteArray(0)))
            }
            """,
            expectedOutput: """
            true
            true
            false
            false
            false
            false
            true
            false
            false
            true

            """
        )
    }
}
