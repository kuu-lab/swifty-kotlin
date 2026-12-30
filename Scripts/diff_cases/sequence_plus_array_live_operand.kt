fun main() {
    val array = arrayOf(2, 3)
    val appendedArray = sequenceOf(1) + array
    array[0] = 4
    println(appendedArray.toList())
    array[1] = 5
    println(appendedArray.toList())

    val list = mutableListOf(2, 3)
    val appendedList = sequenceOf(1) + list
    list[0] = 4
    println(appendedList.toList())
    list.add(6)
    println(appendedList.toList())

    val removed = arrayOf(2)
    val remaining = sequenceOf(1, 2, 3) - removed
    removed[0] = 3
    println(remaining.toList())
    removed[0] = 1
    println(remaining.toList())

    val during = arrayOf(2, 3)
    val cursor = (sequenceOf(1) + during).iterator()
    println(cursor.next())
    println(cursor.next())
    during[1] = 7
    println(cursor.next())
    println(cursor.hasNext())
}
