var trace = ""

class Value(val value: Int) {
    operator fun inc(): Value { trace += "inc;"; return Value(value + 1) }
    operator fun dec(): Value { trace += "dec;"; return Value(value - 1) }
}

class Grid {
    var stored = Value(10)
    operator fun get(row: Int, column: Int): Value { trace += "get($row,$column);"; return stored }
    operator fun set(row: Int, column: Int, value: Value) {
        trace += "set($row,$column);"
        stored = Value(value.value * 2)
    }
    var property: Value
        get() { trace += "read;"; return stored }
        set(value) { trace += "write;"; stored = Value(value.value * 2) }
}

val grid = Grid()
val receiver: Grid get() { trace += "receiver;"; return grid }
val row: Int get() { trace += "row;"; return 1 }
fun column(): Int { trace += "column;"; return 2 }

fun main() {
    val previous = receiver[row, column()]++
    println("${previous.value}/${grid.stored.value} $trace")
    trace = ""
    val current = --receiver[row, column()]
    println("${current.value}/${grid.stored.value} $trace")
    trace = ""
    val property = receiver.property++
    println("${property.value}/${grid.stored.value} $trace")
    trace = ""
    val updated = --receiver.property
    println("${updated.value}/${grid.stored.value} $trace")
}
