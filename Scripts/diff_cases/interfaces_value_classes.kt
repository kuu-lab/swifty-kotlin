// DIFF_JVM

private interface Renderer<T> {
    fun render(value: T): String = "[$value]"
}

private class IntRenderer : Renderer<Int>

@JvmInline
value class UserKey(val raw: Int)

private interface KeySource {
    fun key(): UserKey
}

private class FixedKeySource(private val value: UserKey) : KeySource {
    override fun key(): UserKey = value
}

private interface Ranked : Comparable<Ranked> {
    val rank: Int
    override fun compareTo(other: Ranked): Int = rank.compareTo(other.rank)
}

private class BronzeRank : Ranked { override val rank = 1 }
private class GoldRank : Ranked { override val rank = 3 }

private fun <T : Comparable<T>> maxOfTwo(first: T, second: T): T =
    if (first >= second) first else second

fun caseInterfaceDefaultDispatch(): String {
    val renderer: Renderer<Int> = IntRenderer()
    return renderer.render(42)
}

fun caseValueClassGenericDispatch(): String {
    val source: KeySource = FixedKeySource(UserKey(17))
    val values = listOf(source.key())
    return "${values.single().raw}|${values.map { it.raw }.single()}"
}

fun caseErasedComparableDispatch(): String {
    val bronze: Ranked = BronzeRank()
    val gold: Ranked = GoldRank()
    return "${maxOfTwo(bronze, gold).rank}|${bronze < gold}|${gold <= bronze}"
}

fun main() {
    println("[interface_default_dispatch] ${caseInterfaceDefaultDispatch()}")
    println("[value_class_generic_dispatch] ${caseValueClassGenericDispatch()}")
    println("[erased_comparable_dispatch] ${caseErasedComparableDispatch()}")
}
