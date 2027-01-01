// DIFF_WASM
class Tagged : HashMap<String, Int>() {
    var tag = "tagged"
}

class Linked : LinkedHashMap<String, Int>()

class Copied(source: Map<String, Int>) : HashMap<String, Int>(source) {
    var tag = "copied"
}

class Counting : HashMap<String, Int>() {
    var puts = 0
    var gets = 0

    override fun put(key: String, value: Int): Int? {
        puts++
        return super.put(key, value * 10)
    }

    override fun get(key: String): Int? {
        gets++
        return super.get(key)
    }
}

class Fixed : AbstractMap<String, Int>() {
    override val entries: Set<Map.Entry<String, Int>>
        get() = mapOf("y" to 25, "z" to 26).entries
}

data class Holder(val map: HashMap<String, Int>)

class Bag : AbstractMutableCollection<Int>() {
    private val items = mutableListOf<Int>()
    override val size: Int get() = items.size
    override fun iterator(): MutableIterator<Int> = items.iterator()
    override fun add(element: Int): Boolean = items.add(element * 10)
}

fun append(sink: MutableCollection<Int>) {
    println("${sink.add(1)} ${sink.add(2)} $sink")
}

fun transform() {
    println(listOf("a", "bb").map { it.length })
    println(listOf("a", "bb", "cc").map { it.length.toString() })
    println(listOf(1, 2, 3).filter { it % 2 == 1 })
    println(listOf("a", "bb", "a").groupBy { it })
    println(listOf(1, 2).mapTo(mutableListOf(0)) { it * 2 })
    println(listOf(1, 2, 2).mapTo(mutableSetOf<Int>()) { it })
    val sized: Any = ArrayList<Int>(2)
    val fixed: Any = listOf(1)
    println("${sized is List<*>} ${sized is MutableList<*>} ${fixed is List<*>} ${fixed is Collection<*>} ${fixed is Set<*>}")
    append(mutableListOf(0))
    append(mutableSetOf(1))
    append(Bag())
    var leaked: MutableList<Int>? = null
    println(buildList { leaked = this; add(1) })
    val frozen: MutableCollection<Int> = leaked!!
    try {
        frozen.add(2)
        println("added")
    } catch (e: UnsupportedOperationException) {
        println("unsupported")
    }
}

fun fill(map: MutableMap<String, Int>) {
    map["a"] = 1
    map["b"] = 2
    map.put("c", 3)
}

fun <M : Map<String, Int>> copyFromBound(source: M) {
    println(HashMap<String, Int>(source))
    println(LinkedHashMap<String, Int>(source))
}

fun exercise(map: MutableMap<String, Int>) {
    fill(map)
    println(map)
    println("${map.size} ${map["b"]} ${map.containsKey("c")} ${map.containsValue(9)} ${map.isEmpty()}")
    println("${map.keys} ${map.values}")
    for (entry in map.entries) println("${entry.key}:${entry.value}")
    println("${map.remove("a")} ${map.size}")
    map.clear()
    println("${map.size} $map")
}

fun main() {
    transform()
    println(listOf(1, 2).map { it * 3 })
    exercise(HashMap<String, Int>())
    exercise(LinkedHashMap<String, Int>())
    exercise(HashMap<String, Int>(16))
    exercise(LinkedHashMap<String, Int>(16, 0.75f))
    exercise(Tagged())
    exercise(Linked())

    val direct = Tagged()
    direct["a"] = 1
    direct.put("b", 2)
    println("${direct["a"]} ${direct.get("b")} ${direct.size} ${direct.containsKey("b")} $direct")

    val tagged = Tagged()
    fill(tagged)
    println("${tagged.tag} $tagged ${tagged.size}")
    tagged.tag = "renamed"
    println("${tagged.tag} $tagged")

    val counting = Counting()
    fill(counting)
    println("${counting["a"]} ${counting["b"]} ${counting.puts} ${counting.gets} $counting")
    val readOnly: Map<String, Int> = counting
    println("${readOnly["a"]} ${counting.gets}")

    val left = Tagged()
    val right = Tagged()
    fill(left)
    fill(right)
    println("${left == right} ${left == Tagged()}")

    println(HashMap<String, Int>(hashMapOf("a" to 1, "b" to 2)))
    println(HashMap<String, Int>(linkedMapOf("a" to 1, "b" to 2)))
    println(HashMap<String, Int>(mutableMapOf("a" to 1, "b" to 2)))
    println(HashMap<String, Int>(mapOf("a" to 1)))
    println(HashMap<String, Int>(mapOf("a" to 1, "b" to 2)))
    println(HashMap<String, Int>(emptyMap()))
    println(HashMap<String, Int>(mapOf("a" to 1, "b" to 2).toMutableMap()))
    println(HashMap(listOf("a", "b").groupBy { it }))
    println(HashMap(listOf("a", "b").associate { it to it.length }))
    println(HashMap<String, Int>(Fixed()))
    println(LinkedHashMap<String, Int>(Fixed()))
    println(HashMap<String, Int>(tagged))
    println(LinkedHashMap<String, Int>(tagged))
    val widened: Map<String, Int> = Fixed()
    println(HashMap<String, Int>(widened))
    copyFromBound(Fixed())

    val copied = Copied(mapOf("a" to 1, "b" to 2))
    println("${copied.tag} $copied ${copied.size}")
    println(Copied(Fixed()))

    val holder = Holder(HashMap())
    fill(holder.map)
    println(holder)
    println(holder == Holder(HashMap(holder.map)))

    val constructed = HashMap<String, Int>()
    fill(constructed)
    val factory = hashMapOf("a" to 1, "b" to 2, "c" to 3)
    println("${constructed == factory} ${factory == constructed} ${constructed.hashCode() == factory.hashCode()}")
    println("${tagged == factory} ${factory == tagged} ${tagged.hashCode() == factory.hashCode()}")
}
