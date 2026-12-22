// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

interface Labeled { val label: String }

enum class Room : Labeled {
    NORTH, SOUTH;

    override val label = "$name:$ordinal"

    fun local(name: String, ordinal: Int) = "$name:$ordinal"

    companion object {
        fun first(): Room = entries[0]
        fun size(): Int = entries.size
    }
}

private fun caseImplicitEnumReceiver() {
    val results = mutableListOf<String>()
    val north: Labeled = Room.first()
    observeDeclarationParity(results, north.label)
    observeDeclarationParity(results, Room.SOUTH.label)
    observeDeclarationParity(results, Room.SOUTH.local("local", 7))
    observeDeclarationParity(results, Room.size())
    check(results == listOf(
        "NORTH:0", "SOUTH:1", "local:7", "2"
    ))
}

fun main() {
    println("[implicit_enum_receiver]")
    caseImplicitEnumReceiver()
}
