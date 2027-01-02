fun numbers(): Sequence<Int> = sequenceOf(1, 2, 3)

@Suppress("DEPRECATION")
fun anyReturns(): String {
    numbers().any { if (it == 2) return "any"; false }
    return "any fell through"
}

@Suppress("DEPRECATION")
fun allReturns(): String {
    numbers().all { if (it == 2) return "all"; true }
    return "all fell through"
}

@Suppress("DEPRECATION")
fun noneReturns(): String {
    numbers().none { if (it == 2) return "none"; false }
    return "none fell through"
}

@Suppress("DEPRECATION")
fun countReturns(): String {
    numbers().count { if (it == 2) return "count"; true }
    return "count fell through"
}

@Suppress("DEPRECATION")
fun indexOfFirstReturns(): String {
    numbers().indexOfFirst { if (it == 2) return "indexOfFirst"; false }
    return "indexOfFirst fell through"
}

@Suppress("DEPRECATION")
fun indexOfLastReturns(): String {
    numbers().indexOfLast { if (it == 2) return "indexOfLast"; false }
    return "indexOfLast fell through"
}

@Suppress("DEPRECATION")
fun maxOfWithReturns(): String {
    numbers().maxOfWith(naturalOrder<Int>()) { if (it == 2) return "maxOfWith"; it }
    return "maxOfWith fell through"
}

@Suppress("DEPRECATION")
fun maxOfWithOrNullReturns(): String {
    numbers().maxOfWithOrNull(naturalOrder<Int>()) { if (it == 2) return "maxOfWithOrNull"; it }
    return "maxOfWithOrNull fell through"
}

@Suppress("DEPRECATION")
fun minOfWithReturns(): String {
    numbers().minOfWith(naturalOrder<Int>()) { if (it == 2) return "minOfWith"; it }
    return "minOfWith fell through"
}

@Suppress("DEPRECATION")
fun minOfWithOrNullReturns(): String {
    numbers().minOfWithOrNull(naturalOrder<Int>()) { if (it == 2) return "minOfWithOrNull"; it }
    return "minOfWithOrNull fell through"
}

@Suppress("DEPRECATION")
fun partitionReturns(): String {
    numbers().partition { if (it == 2) return "partition"; true }
    return "partition fell through"
}

@Suppress("DEPRECATION")
fun sumByReturns(): String {
    numbers().sumBy { if (it == 2) return "sumBy"; it }
    return "sumBy fell through"
}

@Suppress("DEPRECATION")
fun sumByDoubleReturns(): String {
    numbers().sumByDouble { if (it == 2) return "sumByDouble"; 1.0 }
    return "sumByDouble fell through"
}

@Suppress("DEPRECATION")
fun sumOfIntReturns(): String {
    numbers().sumOf { if (it == 2) return "sumOfInt"; it }
    return "sumOfInt fell through"
}

@Suppress("DEPRECATION")
fun sumOfDoubleReturns(): String {
    numbers().sumOf { if (it == 2) return "sumOfDouble"; 1.0 }
    return "sumOfDouble fell through"
}

fun groupingByStillGroups(): Map<Int, Int> = listOf(1, 2, 3, 4).groupingBy { it % 2 }.eachCount()

fun main() {
    println(anyReturns())
    println(allReturns())
    println(noneReturns())
    println(countReturns())
    println(indexOfFirstReturns())
    println(indexOfLastReturns())
    println(maxOfWithReturns())
    println(maxOfWithOrNullReturns())
    println(minOfWithReturns())
    println(minOfWithOrNullReturns())
    println(partitionReturns())
    println(sumByReturns())
    println(sumByDoubleReturns())
    println(sumOfIntReturns())
    println(sumOfDoubleReturns())
    println(groupingByStillGroups())
    println(numbers().partition { it > 1 })
}
