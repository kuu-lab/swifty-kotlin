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

fun expectUpdate(result: Value, expectedResult: Int, expectedStored: Int, expectedTrace: String) {
    if (result.value != expectedResult || grid.stored.value != expectedStored || trace != expectedTrace) {
        val failure: Any? = null
        failure!!
    }
    trace = ""
}

fun main() {
    val previous = receiver[row, column()]++
    expectUpdate(previous, 10, 22, "receiver;row;column;get(1,2);inc;set(1,2);")
    val current = --receiver[row, column()]
    expectUpdate(current, 42, 42, "receiver;row;column;get(1,2);dec;set(1,2);get(1,2);")
    val property = receiver.property++
    expectUpdate(property, 42, 86, "receiver;read;inc;write;")
    val updated = --receiver.property
    expectUpdate(updated, 170, 170, "receiver;read;dec;write;read;")
}
