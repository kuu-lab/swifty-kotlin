// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
// The original implicit receiver cases need the embedded-reference JVM classpath.

sealed class Result {
    data class Ok(val value: Int) : Result()
    data class Err(val message: String) : Result()
}
fun Result.text(): String = when (this) {
    is Result.Ok -> "ok$value"
    is Result.Err -> "err:$message"
}
sealed class Root
class Leaf(var value: Int) : Root() {
    fun describe(): String = "leaf$value"
}
fun Root.read(): Int = when (this) { is Leaf -> value }
fun Root.mutate(): String = when (this) { is Leaf -> { value++; describe() } }
fun Root.explicit(): Int = when (this) { is Leaf -> (this as Leaf).value }

class Decoder(val value: Int)
class Buffer
fun withBuffer(block: Buffer.() -> Int): Int = Buffer().block()
fun Buffer.nested(block: String.() -> Int): Int = "inner".block()
inline fun Buffer.inlined(block: String.() -> Int): Int = "inline".block()
fun Decoder.decodeImpl(max: Int): Int = value + max
fun Decoder.single(max: Int): Int = withBuffer { decodeImpl(max) }
fun Decoder.nestedDecode(max: Int): Int = withBuffer { nested { decodeImpl(max) } }
fun Decoder.inlineDecode(max: Int): Int = withBuffer { inlined { decodeImpl(max) } }
fun Decoder.explicit(max: Int): Int = withBuffer { nested { this@explicit.decodeImpl(max) } }
fun Decoder.objectDecode(max: Int): Int {
    val action = object { fun run(): Int = withBuffer { nested { decodeImpl(max) } } }
    return action.run()
}
fun String.score(): Int = this.length
fun String.outer(): Int = withBuffer { nested { score() } }
fun withTextBuffer(block: Buffer.() -> String): String = Buffer().block()
fun String.changed(): String = withTextBuffer { replace("a", "x") }
fun String.explicitChanged(): String = withTextBuffer { this@explicitChanged.replace("a", "x") }
fun Any.smartChanged(): String = if (this is String) replace("a", "x") else "other"
fun String.outerPattern(): String = withTextBuffer { toRegex().pattern }
fun String.explicitPattern(): String = withTextBuffer { this@explicitPattern.toRegex().pattern }
class Host(val extra: Int) {
    fun Decoder.adjusted(): Int = value + extra
    fun <T : Decoder> T.genericAdjusted(): Int = value + extra
    fun Decoder.read(): Int = withBuffer { nested { adjusted() } }
    fun Decoder.genericRead(): Int = withBuffer { nested { genericAdjusted() } }
    fun Decoder.explicitGenericRead(): Int = withBuffer { this@explicitGenericRead.genericAdjusted() }
    fun run(): Int = Decoder(4).read()
    fun genericRun(): Int = Decoder(4).genericRead()
    fun explicitGenericRun(): Int = Decoder(4).explicitGenericRead()
}

fun caseSmartCastImplicitReceivers() {
    val observed = mutableListOf<String>()
    observed.add((listOf<Result>(Result.Ok(1), Result.Err("bad")).map { it.text() }).toString())
    val leaf: Root = Leaf(7)
    observed.add((leaf.read()).toString())
    observed.add((leaf.mutate()).toString())
    observed.add((leaf.explicit()).toString())
    check(observed == listOf(
        "[ok1, err:bad]", "7", "leaf8", "8",
    ))
    for (line in observed) println(line)
}

fun caseNestedOuterExtensionReceivers() {
    val observed = mutableListOf<String>()
    observed.add((Decoder(7).single(3)).toString())
    observed.add((Decoder(20).nestedDecode(4)).toString())
    observed.add((Decoder(8).inlineDecode(2)).toString())
    observed.add((Decoder(10).explicit(5)).toString())
    observed.add((Decoder(12).objectDecode(5)).toString())
    observed.add(("outer".outer()).toString())
    observed.add((Host(6).run()).toString())
    observed.add(("aba".changed()).toString())
    observed.add(("aba".explicitChanged()).toString())
    observed.add((Host(6).genericRun()).toString())
    observed.add((Host(6).explicitGenericRun()).toString())
    observed.add(("aba".smartChanged()).toString())
    observed.add(("aba".outerPattern()).toString())
    observed.add(("aba".explicitPattern()).toString())
    check(observed == listOf(
        "10", "24", "10", "15", "17", "5", "10",
        "xbx", "xbx", "10", "10", "xbx", "aba", "aba",
    ))
    for (line in observed) println(line)
}

lateinit var top: String
class EmbeddedLateinitBox {
    lateinit var text: String
    fun ready(): Boolean = this::text.isInitialized
}
private fun caseM10LateinitFieldsLocalsAndInitializationQuery() {
    val box = EmbeddedLateinitBox()
    println(::top.isInitialized); println(box.ready())
    try { println(top) } catch (e: UninitializedPropertyAccessException) { println(e.message) }
    try { println(box.text) } catch (e: UninitializedPropertyAccessException) { println(e.message) }
    top = "top"; box.text = "member"
    println(::top.isInitialized); println(box.ready()); println(top); println(box.text)
    lateinit var local: String
    val read = { local }
    try { println(read()) } catch (e: UninitializedPropertyAccessException) { println(e.message) }
    local = "local"; println(read())
}

fun main() {
    println("[m10_lateinit_fields_locals_and_initialization_query]")
    caseM10LateinitFieldsLocalsAndInitializationQuery()
    println("[smart_cast_implicit_receivers]")
    caseSmartCastImplicitReceivers()
    println("[nested_outer_extension_receivers]")
    caseNestedOuterExtensionReceivers()
}
