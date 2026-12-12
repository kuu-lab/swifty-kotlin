import kotlin.reflect.KProperty

class MutableDelegate(private var current: Int) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = current
    operator fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) { current = value }
}

var topLevelValue: Int by MutableDelegate(1)

object Singleton {
    var value: Int by MutableDelegate(2)
}

class Holder(initial: Int) {
    var value: Int by MutableDelegate(initial)
}

fun main() {
    val first = Holder(3)
    val second = Holder(4)
    first.value = 5
    second.value = 6
    println(first.value)
    println(second.value)

    topLevelValue = 7
    println(topLevelValue)
    Singleton.value = 8
    println(Singleton.value)

    val firstObject = object {
        var value: Int by MutableDelegate(9)
    }
    val secondObject = object {
        var value: Int by MutableDelegate(10)
    }
    firstObject.value = 11
    secondObject.value = 12
    println(firstObject.value)
    println(secondObject.value)
}
