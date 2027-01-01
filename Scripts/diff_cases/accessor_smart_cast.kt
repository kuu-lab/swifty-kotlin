class Holder(private val n: Int?, private val failure: Throwable?, private val label: String) {
    val size: Int
        get() {
            return if (n != null) n else -1
        }
    val qualified: Int
        get() {
            return if (this.n != null) this.n else -2
        }
    val checked: String
        get() {
            if (failure != null) throw failure
            return this.label
        }
    var last: Int = 0
        set(value) {
            field = if (n != null) n + value else value
        }
    val later: () -> Int
        get() {
            return { if (n != null) n else -3 }
        }
    inner class Nested {
        val outer: String
            get() = this@Holder.label
    }
}

interface Sized {
    val size: Int
}

fun sized(n: Int?): Sized = object : Sized {
    private val held: Int? = n
    override val size: Int
        get() {
            return if (this.held != null) this.held else -5
        }
}

fun main() {
    val present = Holder(4, null, "present")
    val absent = Holder(null, IllegalStateException("boom"), "absent")
    println(present.size)
    println(absent.size)
    println(present.qualified)
    println(present.checked)
    println(runCatching { absent.checked }.exceptionOrNull()?.message)
    present.last = 3
    println(present.last)
    absent.last = 3
    println(absent.last)
    println(present.later())
    println(present.Nested().outer)
    println(sized(7).size)
    println(sized(null).size)
}
