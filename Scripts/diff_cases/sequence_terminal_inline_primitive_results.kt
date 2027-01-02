private fun checkBoolean() {
    println("== Boolean")
    val values = sequenceOf(true, false, true)
    val empty = emptySequence<Boolean>()
    println("any ${values.any { println("see $it"); it }}")
    println("all ${values.all { println("see $it"); it }}")
    println("none ${values.none { println("see $it"); it }}")
    println("count ${values.count { println("see $it"); it }}")
    println("indexOfFirst ${values.indexOfFirst { println("see $it"); it }}")
    println("indexOfLast ${values.indexOfLast { println("see $it"); it }}")
    val maxOfWithResult = values.maxOfWith(Comparator<Boolean> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWith $maxOfWithResult")
    println(maxOfWithResult)
    val maxOfWithOrNullResult = values.maxOfWithOrNull(Comparator<Boolean> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWithOrNull $maxOfWithOrNullResult")
    println(maxOfWithOrNullResult)
    val minOfWithResult = values.minOfWith(Comparator<Boolean> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWith $minOfWithResult")
    println(minOfWithResult)
    val minOfWithOrNullResult = values.minOfWithOrNull(Comparator<Boolean> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWithOrNull $minOfWithOrNullResult")
    println(minOfWithOrNullResult)
    println("empty maxOfWithOrNull ${empty.maxOfWithOrNull(Comparator<Boolean> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    println("empty minOfWithOrNull ${empty.minOfWithOrNull(Comparator<Boolean> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    val split = values.partition { println("see $it"); it }
    println("partition $split")
    for (element in split.first) println(element)
    for (element in split.second) println(element)
    println("sumBy ${values.sumBy { println("add $it"); 1 }}")
    println("sumByDouble ${values.sumByDouble { println("add $it"); 0.5 }}")
    println("sumOf ${values.sumOf { println("add $it"); 2 }}")
    println("sumOf ${values.sumOf { println("add $it"); 0.25 }}")
    val grouping = values.asIterable().groupingBy { println("key $it"); it }
    val listGrouping = listOf(true, false, true).groupingBy { println("key $it"); it }
    println("counts ${grouping.eachCount()}")
    for (key in listGrouping.eachCount().keys) println(key)
    println("fold ${listGrouping.fold("") { acc, element -> "$acc/$element" }}")
}

private fun checkChar() {
    println("== Char")
    val values = sequenceOf('A', 'c', 'b')
    val empty = emptySequence<Char>()
    println("any ${values.any { println("see $it"); it != 'A' }}")
    println("all ${values.all { println("see $it"); it != 'A' }}")
    println("none ${values.none { println("see $it"); it != 'A' }}")
    println("count ${values.count { println("see $it"); it != 'A' }}")
    println("indexOfFirst ${values.indexOfFirst { println("see $it"); it != 'A' }}")
    println("indexOfLast ${values.indexOfLast { println("see $it"); it != 'A' }}")
    val maxOfWithResult = values.maxOfWith(Comparator<Char> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWith $maxOfWithResult")
    println(maxOfWithResult)
    val maxOfWithOrNullResult = values.maxOfWithOrNull(Comparator<Char> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWithOrNull $maxOfWithOrNullResult")
    println(maxOfWithOrNullResult)
    val minOfWithResult = values.minOfWith(Comparator<Char> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWith $minOfWithResult")
    println(minOfWithResult)
    val minOfWithOrNullResult = values.minOfWithOrNull(Comparator<Char> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWithOrNull $minOfWithOrNullResult")
    println(minOfWithOrNullResult)
    println("empty maxOfWithOrNull ${empty.maxOfWithOrNull(Comparator<Char> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    println("empty minOfWithOrNull ${empty.minOfWithOrNull(Comparator<Char> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    val split = values.partition { println("see $it"); it != 'A' }
    println("partition $split")
    for (element in split.first) println(element)
    for (element in split.second) println(element)
    println("sumBy ${values.sumBy { println("add $it"); 1 }}")
    println("sumByDouble ${values.sumByDouble { println("add $it"); 0.5 }}")
    println("sumOf ${values.sumOf { println("add $it"); 2 }}")
    println("sumOf ${values.sumOf { println("add $it"); 0.25 }}")
    val grouping = values.asIterable().groupingBy { println("key $it"); it }
    val listGrouping = listOf('A', 'c', 'b').groupingBy { println("key $it"); it }
    println("counts ${grouping.eachCount()}")
    for (key in listGrouping.eachCount().keys) println(key)
    println("fold ${listGrouping.fold("") { acc, element -> "$acc/$element" }}")
}

private fun checkDouble() {
    println("== Double")
    val values = sequenceOf(1.5, -2.0, 3.25)
    val empty = emptySequence<Double>()
    println("any ${values.any { println("see $it"); it > 0.0 }}")
    println("all ${values.all { println("see $it"); it > 0.0 }}")
    println("none ${values.none { println("see $it"); it > 0.0 }}")
    println("count ${values.count { println("see $it"); it > 0.0 }}")
    println("indexOfFirst ${values.indexOfFirst { println("see $it"); it > 0.0 }}")
    println("indexOfLast ${values.indexOfLast { println("see $it"); it > 0.0 }}")
    val maxOfWithResult = values.maxOfWith(Comparator<Double> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWith $maxOfWithResult")
    println(maxOfWithResult)
    val maxOfWithOrNullResult = values.maxOfWithOrNull(Comparator<Double> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWithOrNull $maxOfWithOrNullResult")
    println(maxOfWithOrNullResult)
    val minOfWithResult = values.minOfWith(Comparator<Double> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWith $minOfWithResult")
    println(minOfWithResult)
    val minOfWithOrNullResult = values.minOfWithOrNull(Comparator<Double> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWithOrNull $minOfWithOrNullResult")
    println(minOfWithOrNullResult)
    println("empty maxOfWithOrNull ${empty.maxOfWithOrNull(Comparator<Double> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    println("empty minOfWithOrNull ${empty.minOfWithOrNull(Comparator<Double> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    val split = values.partition { println("see $it"); it > 0.0 }
    println("partition $split")
    for (element in split.first) println(element)
    for (element in split.second) println(element)
    println("sumBy ${values.sumBy { println("add $it"); 1 }}")
    println("sumByDouble ${values.sumByDouble { println("add $it"); 0.5 }}")
    println("sumOf ${values.sumOf { println("add $it"); 2 }}")
    println("sumOf ${values.sumOf { println("add $it"); 0.25 }}")
    val grouping = values.asIterable().groupingBy { println("key $it"); it }
    val listGrouping = listOf(1.5, -2.0, 3.25).groupingBy { println("key $it"); it }
    println("counts ${grouping.eachCount()}")
    for (key in listGrouping.eachCount().keys) println(key)
    println("fold ${listGrouping.fold("") { acc, element -> "$acc/$element" }}")
}

private fun checkLong() {
    println("== Long")
    val values = sequenceOf(5L, -7L, 9000000000L)
    val empty = emptySequence<Long>()
    println("any ${values.any { println("see $it"); it > 0L }}")
    println("all ${values.all { println("see $it"); it > 0L }}")
    println("none ${values.none { println("see $it"); it > 0L }}")
    println("count ${values.count { println("see $it"); it > 0L }}")
    println("indexOfFirst ${values.indexOfFirst { println("see $it"); it > 0L }}")
    println("indexOfLast ${values.indexOfLast { println("see $it"); it > 0L }}")
    val maxOfWithResult = values.maxOfWith(Comparator<Long> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWith $maxOfWithResult")
    println(maxOfWithResult)
    val maxOfWithOrNullResult = values.maxOfWithOrNull(Comparator<Long> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("maxOfWithOrNull $maxOfWithOrNullResult")
    println(maxOfWithOrNullResult)
    val minOfWithResult = values.minOfWith(Comparator<Long> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWith $minOfWithResult")
    println(minOfWithResult)
    val minOfWithOrNullResult = values.minOfWithOrNull(Comparator<Long> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }
    println("minOfWithOrNull $minOfWithOrNullResult")
    println(minOfWithOrNullResult)
    println("empty maxOfWithOrNull ${empty.maxOfWithOrNull(Comparator<Long> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    println("empty minOfWithOrNull ${empty.minOfWithOrNull(Comparator<Long> { a, b -> println("compare $a $b"); a.compareTo(b) }) { println("pick $it"); it }}")
    val split = values.partition { println("see $it"); it > 0L }
    println("partition $split")
    for (element in split.first) println(element)
    for (element in split.second) println(element)
    println("sumBy ${values.sumBy { println("add $it"); 1 }}")
    println("sumByDouble ${values.sumByDouble { println("add $it"); 0.5 }}")
    println("sumOf ${values.sumOf { println("add $it"); 2 }}")
    println("sumOf ${values.sumOf { println("add $it"); 0.25 }}")
    val grouping = values.asIterable().groupingBy { println("key $it"); it }
    val listGrouping = listOf(5L, -7L, 9000000000L).groupingBy { println("key $it"); it }
    println("counts ${grouping.eachCount()}")
    for (key in listGrouping.eachCount().keys) println(key)
    println("fold ${listGrouping.fold("") { acc, element -> "$acc/$element" }}")
}

fun main() {
    checkBoolean()
    checkChar()
    checkDouble()
    checkLong()
}
