fun destructure(): String {
    val (a, b) = Parts()
    return a + b
}

fun iterate(): Int {
    var sum = 0
    for (x in Numbers()) sum += x
    for ((first, second) in Groups()) sum += first.length + second
    return sum
}

fun step(): Int {
    var x = Step(0)
    val before = x++
    val after = ++x
    x--
    return before.value * 100 + after.value * 10 + x.value
}

fun main() {
    println(destructure())
    println(iterate())
    println(step())
}

class Parts {
    operator fun component1() = "left-"
    operator fun component2() = "right"
}

class Numbers {
    operator fun iterator() = Countdown()
}

class Countdown {
    private var current = 3
    operator fun hasNext() = current > 0
    operator fun next() = current--
}

class Group {
    operator fun component1() = "ab"
    operator fun component2() = 10
}

class Groups

operator fun Groups.iterator() = GroupIterator()

class GroupIterator {
    private var done = false
    operator fun hasNext() = !done
    operator fun next(): Group {
        done = true
        return Group()
    }
}

class Step(val value: Int) {
    operator fun inc() = Step(value + 1)
    operator fun dec() = Step(value - 1)
}
