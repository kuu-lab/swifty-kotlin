fun main() {
    val map: MutableMap<Number, String?> = linkedMapOf(1 to "old")
    val incoming: Map<Int, String?> = linkedMapOf(1 to null, 2 to "new")
    map.putAll(from = incoming)
    println(map)
    map.putAll(from = emptyMap<Int, String?>())
    println(map)
    val copy: (Map<out Number, String?>) -> Unit = map::putAll
    copy(linkedMapOf(3L to "wide"))
    println(map)
    copy(map)
    println(map)
}
