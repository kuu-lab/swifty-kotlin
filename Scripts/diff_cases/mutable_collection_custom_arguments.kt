class Source(private val items: List<Int>, private val failAt: Int = -1) : Collection<Int> {
    override val size: Int get() = items.size
    override fun isEmpty() = items.isEmpty()
    override fun contains(element: Int): Boolean {
        if (element == failAt) throw IllegalStateException("contains failed")
        return items.contains(element)
    }
    override fun containsAll(elements: Collection<Int>) = items.containsAll(elements)
    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        var index = 0
        override fun hasNext() = index < items.size
        override fun next(): Int {
            if (index == failAt) throw IllegalStateException("next failed")
            return items[index++]
        }
    }
}

class Copy(source: Collection<Int>) : ArrayList<Int>(source)

class Items<T>(private val items: List<T>) : AbstractList<T>() {
    override val size: Int get() = items.size
    override fun get(index: Int): T = items[index]
}

class Key(val name: String)

class Identical(private val wanted: Key) : Collection<Key> {
    override val size: Int get() = 1
    override fun isEmpty() = false
    override fun contains(element: Key) = element === wanted
    override fun containsAll(elements: Collection<Key>) = elements.all { contains(it) }
    override fun iterator(): Iterator<Key> = listOf(wanted).iterator()
}

class Probe(private val items: List<Int>, private val onContains: () -> Unit) : AbstractList<Int>() {
    override val size: Int get() = items.size
    override fun get(index: Int) = items[index]
    override fun contains(element: Int): Boolean {
        onContains()
        return items.indexOf(element) >= 0
    }
}

fun mutating(label: String, target: MutableCollection<Int>, mutate: () -> Unit, action: (Collection<Int>) -> Boolean) {
    var first = true
    val argument = Probe(listOf(2, 4, 6, 8, 10)) {
        if (first) {
            first = false
            mutate()
        }
    }
    val outcome = try { action(argument).toString() } catch (e: RuntimeException) { "threw" }
    println("$label $outcome $target")
}

class Item(val id: Int)

fun churn() {
    System.gc()
    var index = 0
    while (index < 20) {
        Item(-1)
        index++
    }
}

class Fresh(private val count: Int) : Collection<Item> {
    override val size: Int get() = count
    override fun isEmpty() = count == 0
    override fun contains(element: Item): Boolean {
        churn()
        return element.id % 2 == 0
    }
    override fun containsAll(elements: Collection<Item>) = elements.all { contains(it) }
    override fun iterator(): Iterator<Item> = object : Iterator<Item> {
        var index = 0
        override fun hasNext(): Boolean {
            churn()
            return index < count
        }
        override fun next() = Item(index++)
    }
}

fun show(label: String, items: Collection<Item>) {
    churn()
    println("$label ${items.size} ${items.sumOf { it.id }}")
}

fun collectDuringCallbacks() {
    val list = mutableListOf<Item>()
    list.addAll(Fresh(20))
    show("fresh list addAll", list)
    list.addAll(1, Fresh(5))
    show("fresh list addAll at", list)
    list.removeAll(Fresh(0))
    show("fresh list removeAll", list)
    list.retainAll(Fresh(0))
    show("fresh list retainAll", list)
    val set = mutableSetOf<Item>()
    set.addAll(Fresh(20))
    show("fresh set addAll", set)
    set.removeAll(Fresh(0))
    show("fresh set removeAll", set)
    set.retainAll(Fresh(0))
    show("fresh set retainAll", set)
    show("fresh ArrayList copy", ArrayList(Fresh(20)))
    show("fresh HashSet copy", HashSet(Fresh(20)))
    println("fresh containsAll ${list.containsAll(Fresh(3))}")
}

fun <T : Collection<Int>> hashCopy(source: T) = HashSet(source)
fun <T : Collection<Int>> arrayCopy(source: T) = ArrayList(source)
fun <T : Collection<Int>> linkedCopy(source: T) = LinkedHashSet(source)

fun attempt(label: String, target: Any, action: () -> Any?) {
    val outcome = try { action().toString() } catch (e: IllegalStateException) { e.message }
    println("$label $outcome $target")
}

fun main() {
    val even = Source(listOf(2, 4))
    val broken = Source(listOf(7, 8), 1)

    val list = mutableListOf(1, 2, 3)
    attempt("list addAll", list) { list.addAll(even) }
    attempt("list addAll at", list) { list.addAll(1, even) }
    attempt("list removeAll", list) { list.removeAll(even) }
    attempt("list retainAll", list) { list.retainAll(Source(listOf(3))) }
    attempt("list addAll throws", list) { list.addAll(broken) }

    val arrayList = ArrayList<Int>()
    attempt("arrayList addAll", arrayList) { arrayList.addAll(even) }
    attempt("arrayList removeAll", arrayList) { arrayList.removeAll(Source(listOf(2))) }
    attempt("arrayList retainAll", arrayList) { arrayList.retainAll(Source(listOf(9))) }
    attempt("arrayList addAll throws", arrayList) { arrayList.addAll(broken) }

    val collection: MutableCollection<Int> = mutableListOf(1, 2, 3)
    attempt("collection addAll", collection) { collection.addAll(even) }
    attempt("collection removeAll", collection) { collection.removeAll(even) }
    attempt("collection retainAll", collection) { collection.retainAll(Source(listOf(1))) }

    val set = mutableSetOf(1, 2, 3)
    attempt("set addAll", set) { set.addAll(even) }
    attempt("set removeAll", set) { set.removeAll(even) }
    attempt("set retainAll", set) { set.retainAll(Source(listOf(1, 3), 0)) }
    attempt("set addAll throws", set) { set.addAll(broken) }

    val hashSet = HashSet<Int>()
    attempt("hashSet addAll", hashSet) { hashSet.addAll(even) }
    attempt("hashSet removeAll", hashSet) { hashSet.removeAll(Source(listOf(2))) }
    attempt("hashSet retainAll", hashSet) { hashSet.retainAll(Source(listOf(9))) }

    for (name in listOf("removeAll", "retainAll")) {
        val argument = Source(listOf(1, 3, 5, 7), 2)
        val partialList = mutableListOf(1, 2, 3)
        attempt("list $name contains throws", partialList) {
            if (name == "removeAll") partialList.removeAll(argument) else partialList.retainAll(argument)
        }
        val partialSet = mutableSetOf(1, 2, 3)
        attempt("set $name contains throws", partialSet) {
            if (name == "removeAll") partialSet.removeAll(argument) else partialSet.retainAll(argument)
        }
    }

    val iterated = mutableSetOf(1, 2, 3)
    attempt("set removeAll iterator throws", iterated) { iterated.removeAll(Source(listOf(1, 2), 1)) }

    val map = linkedMapOf(1 to 10, 2 to 20, 3 to 30, 4 to 40)
    attempt("keys removeAll", map) { map.keys.removeAll(Source(listOf(1))) }
    attempt("keys retainAll", map) { map.keys.retainAll(Source(listOf(2, 3))) }
    attempt("values removeAll", map) { map.values.removeAll(Source(listOf(20))) }
    attempt("values retainAll", map) { map.values.retainAll(Source(listOf(99))) }

    val duplicates = mutableListOf(1, 2, 1)
    attempt("duplicates removeAll contains throws", duplicates) { duplicates.removeAll(Source(listOf(1), 2)) }

    val first = Key("same")
    val second = Key("same")
    val keys = mutableListOf(first, second)
    attempt("identity contains retainAll", "") { "${keys.retainAll(Identical(second))} ${keys.size} ${keys[0] === second}" }

    val numbers = listOf(1, 2, 3)
    attempt("containsAll", numbers) { numbers.containsAll(even) }
    attempt("containsAll throws", numbers) { numbers.containsAll(broken) }

    val doubles = mutableListOf(1.5, 2.5, 3.5)
    attempt("double removeAll", doubles) { doubles.removeAll(Items(listOf(2.5))) }
    attempt("double retainAll", doubles) { doubles.retainAll(Items(listOf(3.5))) }
    attempt("double addAll", doubles) { doubles.addAll(Items(listOf(4.5))) }

    val longs = mutableSetOf(1L, 2L, 3L)
    attempt("long removeAll", longs) { longs.removeAll(Items(listOf(2L))) }
    attempt("long containsAll", longs) { longs.containsAll(Items(listOf(1L, 3L))) }

    val entries = linkedMapOf(1 to 10, 2 to 20, 3 to 30)
    val wanted = linkedMapOf(2 to 20)
    attempt("entries removeAll", entries) { entries.entries.removeAll(Items(wanted.entries.toList())) }
    attempt("entries retainAll", entries) { entries.entries.retainAll(Items(linkedMapOf(3 to 30).entries.toList())) }

    attempt("generic HashSet copy", "") { hashCopy(even) }
    attempt("generic ArrayList copy", "") { arrayCopy(even) }
    attempt("generic LinkedHashSet copy", "") { linkedCopy(even) }

    attempt("ArrayList copy", "") { ArrayList(even) }
    attempt("HashSet copy", "") { HashSet(even) }
    attempt("LinkedHashSet copy", "") { LinkedHashSet(even) }
    attempt("subclass copy", "") { Copy(even) }
    attempt("ArrayList copy throws", "") { ArrayList(broken) }
    attempt("HashSet copy throws", "") { HashSet(broken) }
    attempt("LinkedHashSet copy throws", "") { LinkedHashSet(broken) }
    attempt("subclass copy throws", "") { Copy(broken) }
    attempt("HashSet interface copy throws", "") { val source: Collection<Int> = broken; HashSet(source) }

    for (name in listOf("removeAll", "retainAll")) {
        val appended = mutableListOf(1, 2, 3, 4)
        mutating("$name appending", appended, { appended.add(2) }) {
            if (name == "removeAll") appended.removeAll(it) else appended.retainAll(it)
        }
    }
    val replaced = mutableListOf(1, 2, 3, 4)
    mutating("removeAll replacing", replaced, { replaced[1] = 9 }) { replaced.removeAll(it) }
    val grownSet = mutableSetOf(1, 2, 3)
    mutating("set retainAll adding", grownSet, { grownSet.add(99) }) { grownSet.retainAll(it) }
    val shrunk = mutableListOf(1, 2, 3, 4)
    var shrunkFirst = true
    val remover = Probe(listOf(2, 4)) {
        if (shrunkFirst) {
            shrunkFirst = false
            shrunk.removeAt(3)
        }
    }
    println("removeAll removing ${try { shrunk.removeAll(remover); "completed" } catch (e: RuntimeException) { "threw" }}")

    collectDuringCallbacks()
}
