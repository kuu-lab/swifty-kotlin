import java.util.IdentityHashMap
import java.util.TreeMap

private val entriesFailure = IllegalStateException("entries failed")

private class FailingEntries(
    private val entries: Iterator<Map.Entry<String, Int>>,
    private val failNext: Boolean
) : Iterator<Map.Entry<String, Int>> {
    private var count = 0

    override fun hasNext(): Boolean {
        println("hasNext $count")
        if (!failNext && count == 1) throw entriesFailure
        return entries.hasNext()
    }

    override fun next(): Map.Entry<String, Int> {
        println("next $count")
        if (failNext && count == 1) throw entriesFailure
        count++
        return entries.next()
    }
}

class Pair2(override val key: String, override val value: Int) : Map.Entry<String, Int>

class Source(private val backing: Map<String, Int>, private val shape: Int) : Map<String, Int> {
    override val size: Int get() = backing.size
    override val entries: Set<Map.Entry<String, Int>>
        get() = when (shape) {
            0 -> backing.entries
            1 -> backing.entries.map { Pair2(it.key, it.value) as Map.Entry<String, Int> }.toSet()
            else -> {
                object : AbstractSet<Map.Entry<String, Int>>() {
                    override val size: Int get() = backing.size
                    override fun iterator(): Iterator<Map.Entry<String, Int>> {
                        if (backing.containsKey("boom")) throw entriesFailure
                        if (shape >= 3) return FailingEntries(backing.entries.iterator(), shape == 4)
                        return backing.entries.iterator()
                    }
                }
            }
        }
    override val keys: Set<String> get() = backing.keys
    override val values: Collection<Int> get() = backing.values
    override fun isEmpty() = backing.isEmpty()
    override fun containsKey(key: String) = backing.containsKey(key)
    override fun containsValue(value: Int) = backing.containsValue(value)
    override fun get(key: String) = backing[key]
}

class Sub(source: Map<String, Int>) : HashMap<String, Int>(source)

class LinkedSub(source: Map<String, Int>) : LinkedHashMap<String, Int>(source)

fun attempt(label: String, action: () -> Any?) {
    val outcome = try { action().toString() } catch (e: IllegalStateException) {
        check(e === entriesFailure)
        "threw ${e.message}"
    }
    println("$label $outcome")
}

fun copies(label: String, source: Map<String, Int>) {
    attempt("$label HashMap") { HashMap(source).toSortedMap() }
    attempt("$label LinkedHashMap") { LinkedHashMap(source) }
    attempt("$label TreeMap") { TreeMap(source) }
    attempt("$label HashMapSub") { Sub(source).toSortedMap() }
    attempt("$label LinkedHashMapSub") { LinkedSub(source) }
    attempt("$label plus") { mapOf("z" to 0) + source }
    attempt("$label plusLeft") { source + ("z" to 0) }
    attempt("$label toMap") { source.toMap() }
    attempt("$label toMutableMap") { source.toMutableMap() }
    attempt("$label putAll") { LinkedHashMap<String, Int>().also { it.putAll(source) } }
    attempt("$label treePutAll") { TreeMap<String, Int>().also { it.putAll(source) } }
    attempt("$label identityPutAll") { IdentityHashMap<String, Int>().also { it.putAll(source) }.size }
}

fun throwingCopies(source: Map<String, Int>) {
    attempt("throwing HashMap") { HashMap(source) }
    attempt("throwing LinkedHashMap") { LinkedHashMap(source) }
    attempt("throwing TreeMap") { TreeMap(source) }
    attempt("throwing toMap") { source.toMap() }
    attempt("throwing HashMapSub") { Sub(source) }
    attempt("throwing LinkedHashMapSub") { LinkedSub(source) }
    attempt("throwing plus") { mapOf("z" to 0) + source }
    attempt("throwing plusLeft") { source + ("z" to 0) }
    attempt("throwing toMutableMap") { source.toMutableMap() }
    attempt("throwing putAll") { LinkedHashMap<String, Int>().also { it.putAll(source) } }
    attempt("throwing treePutAll") { TreeMap<String, Int>().also { it.putAll(source) } }
    attempt("throwing identityPutAll") { IdentityHashMap<String, Int>().also { it.putAll(source) }.size }
}

fun main() {
    val data = linkedMapOf("b" to 2, "a" to 1)
    for (shape in 0..2) copies("shape$shape", Source(data, shape))
    throwingCopies(Source(mapOf("boom" to 1), 2))
    for (shape in 3..4) {
        val target = linkedMapOf("z" to 0)
        val source: Map<String, Int> = Source(data, shape)
        attempt("partial putAll") { target.putAll(source) }
        println(target)
    }
}
