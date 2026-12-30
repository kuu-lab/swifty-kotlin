@file:OptIn(ExperimentalUnsignedTypes::class)

import kotlin.coroutines.*

fun <T> first(value: T): String = "$value"

fun row(name: String, block: () -> String) {
    try {
        println("$name ${block()}")
    } catch (e: Throwable) {
        println("$name threw ${e::class.simpleName}")
    }
}

fun <T> run0(block: suspend () -> T): T {
    var result: Result<T>? = null
    block.startCoroutine(Continuation(EmptyCoroutineContext) { result = it })
    return result!!.getOrThrow()
}

fun <T> describe(value: T): String {
    val any: Any = value as Any
    return when {
        any is UByteArray -> "UByteArray ${any[0]} ${any.first()}"
        any is UShortArray -> "UShortArray ${any[0]} ${any.first()}"
        any is UIntArray -> "UIntArray ${any[0]} ${any.first()} ${(any[0] as Any) is UInt}"
        any is ULongArray -> "ULongArray ${any[0]} ${any.first()}"
        else -> "other"
    }
}

suspend fun readSuspendUByte(a: UByteArray): String = "${a[0]} ${a.get(1)}"

fun spreadUByte(vararg values: UByte): String = "${values[0]} ${values.joinToString()}"

fun probeUByte() {
    val a = byteArrayOf(-1, -128, 1).asUByteArray()
    val u = ubyteArrayOf((255u).toUByte(), (128u).toUByte(), (1u).toUByte())
    row("UByte index") { "${a[0]} ${a[1]} ${a[2]}" }
    row("UByte get") { "${a.get(0)} ${a.elementAt(1)} ${a.getOrNull(0)} ${a.first()} ${a.last()} ${a.firstOrNull()}" }
    row("UByte forIn") { run { var s = ""; for (e in a) s += "$e,"; s } }
    row("UByte iterator") { run { val it = a.iterator(); var s = ""; while (it.hasNext()) s += "${it.next()},"; s } }
    row("UByte withIndex") { run { var s = ""; for ((i, e) in a.withIndex()) s += "$i=$e,"; s } }
    row("UByte toList") { "${a.toList()} ${a.asList()} ${a.toMutableList()}" }
    row("UByte toSet") { "${a.toSet()} ${a.toTypedArray().toList()}" }
    row("UByte contentToString") { a.contentToString() }
    row("UByte contentEquals") { "${a.contentEquals(u)} ${u.contentEquals(a)} ${a.toList() == u.toList()}" }
    row("UByte contentHash") { "${a.contentHashCode() == u.contentHashCode()} ${a.toList().hashCode() == u.toList().hashCode()}" }
    row("UByte sum") { "${a.sum()} ${a.sumOf { it.toLong() }}" }
    row("UByte compare") { "${a[0] > a[2]} ${a[0] == (255u).toUByte()} ${a[0].compareTo(a[1]) > 0} ${a.maxOrNull()} ${a.minOrNull()}" }
    row("UByte joinToString") { a.joinToString("|") }
    row("UByte destructure") { run { val (x, y, z) = a; "$x $y $z" } }
    row("UByte in") { "${(255u).toUByte() in a} ${a.contains((128u).toUByte())} ${a.indexOf((255u).toUByte())} ${a.lastIndexOf((128u).toUByte())}" }
    row("UByte sorted") { "${a.sorted()} ${a.sortedDescending()} ${a.reversed()}" }
    row("UByte sortCopy") { run { val c = a.copyOf(); c.sort(); c.contentToString() } }
    row("UByte hof") { "${a.map { it.toString() }} ${a.filter { it > (1u).toUByte() }} ${a.fold("") { s, e -> "$s$e;" }} ${a.any { it == (255u).toUByte() }} ${a.count { it > (1u).toUByte() }}" }
    row("UByte generic") { run { val x: Any = a[0]; val l: List<Any> = a.toList(); "$x ${x.hashCode() == u[0].hashCode()} ${x == u[0]} ${l[0] == (u[0] as Any)} ${x is UByte}" } }
    row("UByte genericFun") { "${first(a[0])} ${first(a[1])}" }
    row("UByte copies") { "${a.copyOf().contentToString()} ${a.copyOfRange(0, 2).contentToString()} ${a.sliceArray(0..1).contentToString()} ${(a + (255u).toUByte()).contentToString()}" }
    row("UByte string") { "${a[0].toString()} " + a[1] + " ${a[0].toLong()} ${a[0].toInt()}" }
    row("UByte lambda") { val read = { i: Int -> a[i] }; "${read(0)} ${read(1)}" }
    row("UByte suspend") { run0 { readSuspendUByte(a) } }
    row("UByte isCheck") { describe(a) }
    row("UByte withIndexDestructure") { var s = ""; for ((i, v) in a.withIndex()) s += "$i:${v.toString()};"; s }
    row("UByte vararg") { spreadUByte(*a) }
    row("UByte compound") { val c = byteArrayOf(-1, -128, 1).asUByteArray(); val old = c[0]++; val next = c[1]++; "$old ${c[0]} $next ${c[1]}" }
}

suspend fun readSuspendUShort(a: UShortArray): String = "${a[0]} ${a.get(1)}"

fun spreadUShort(vararg values: UShort): String = "${values[0]} ${values.joinToString()}"

fun probeUShort() {
    val a = shortArrayOf(-1, -32768, 1).asUShortArray()
    val u = ushortArrayOf((65535u).toUShort(), (32768u).toUShort(), (1u).toUShort())
    row("UShort index") { "${a[0]} ${a[1]} ${a[2]}" }
    row("UShort get") { "${a.get(0)} ${a.elementAt(1)} ${a.getOrNull(0)} ${a.first()} ${a.last()} ${a.firstOrNull()}" }
    row("UShort forIn") { run { var s = ""; for (e in a) s += "$e,"; s } }
    row("UShort iterator") { run { val it = a.iterator(); var s = ""; while (it.hasNext()) s += "${it.next()},"; s } }
    row("UShort withIndex") { run { var s = ""; for ((i, e) in a.withIndex()) s += "$i=$e,"; s } }
    row("UShort toList") { "${a.toList()} ${a.asList()} ${a.toMutableList()}" }
    row("UShort toSet") { "${a.toSet()} ${a.toTypedArray().toList()}" }
    row("UShort contentToString") { a.contentToString() }
    row("UShort contentEquals") { "${a.contentEquals(u)} ${u.contentEquals(a)} ${a.toList() == u.toList()}" }
    row("UShort contentHash") { "${a.contentHashCode() == u.contentHashCode()} ${a.toList().hashCode() == u.toList().hashCode()}" }
    row("UShort sum") { "${a.sum()} ${a.sumOf { it.toLong() }}" }
    row("UShort compare") { "${a[0] > a[2]} ${a[0] == (65535u).toUShort()} ${a[0].compareTo(a[1]) > 0} ${a.maxOrNull()} ${a.minOrNull()}" }
    row("UShort joinToString") { a.joinToString("|") }
    row("UShort destructure") { run { val (x, y, z) = a; "$x $y $z" } }
    row("UShort in") { "${(65535u).toUShort() in a} ${a.contains((32768u).toUShort())} ${a.indexOf((65535u).toUShort())} ${a.lastIndexOf((32768u).toUShort())}" }
    row("UShort sorted") { "${a.sorted()} ${a.sortedDescending()} ${a.reversed()}" }
    row("UShort sortCopy") { run { val c = a.copyOf(); c.sort(); c.contentToString() } }
    row("UShort hof") { "${a.map { it.toString() }} ${a.filter { it > (1u).toUShort() }} ${a.fold("") { s, e -> "$s$e;" }} ${a.any { it == (65535u).toUShort() }} ${a.count { it > (1u).toUShort() }}" }
    row("UShort generic") { run { val x: Any = a[0]; val l: List<Any> = a.toList(); "$x ${x.hashCode() == u[0].hashCode()} ${x == u[0]} ${l[0] == (u[0] as Any)} ${x is UShort}" } }
    row("UShort genericFun") { "${first(a[0])} ${first(a[1])}" }
    row("UShort copies") { "${a.copyOf().contentToString()} ${a.copyOfRange(0, 2).contentToString()} ${a.sliceArray(0..1).contentToString()} ${(a + (65535u).toUShort()).contentToString()}" }
    row("UShort string") { "${a[0].toString()} " + a[1] + " ${a[0].toLong()} ${a[0].toInt()}" }
    row("UShort lambda") { val read = { i: Int -> a[i] }; "${read(0)} ${read(1)}" }
    row("UShort suspend") { run0 { readSuspendUShort(a) } }
    row("UShort isCheck") { describe(a) }
    row("UShort withIndexDestructure") { var s = ""; for ((i, v) in a.withIndex()) s += "$i:${v.toString()};"; s }
    row("UShort vararg") { spreadUShort(*a) }
    row("UShort compound") { val c = shortArrayOf(-1, -32768, 1).asUShortArray(); val old = c[0]++; val next = c[1]++; "$old ${c[0]} $next ${c[1]}" }
}

suspend fun readSuspendUInt(a: UIntArray): String = "${a[0]} ${a.get(1)}"

fun spreadUInt(vararg values: UInt): String = "${values[0]} ${values.joinToString()}"

fun probeUInt() {
    val a = intArrayOf(-1, -2147483647 - 1, 1).asUIntArray()
    val u = uintArrayOf(4294967295u, 2147483648u, 1u)
    row("UInt index") { "${a[0]} ${a[1]} ${a[2]}" }
    row("UInt get") { "${a.get(0)} ${a.elementAt(1)} ${a.getOrNull(0)} ${a.first()} ${a.last()} ${a.firstOrNull()}" }
    row("UInt forIn") { run { var s = ""; for (e in a) s += "$e,"; s } }
    row("UInt iterator") { run { val it = a.iterator(); var s = ""; while (it.hasNext()) s += "${it.next()},"; s } }
    row("UInt withIndex") { run { var s = ""; for ((i, e) in a.withIndex()) s += "$i=$e,"; s } }
    row("UInt toList") { "${a.toList()} ${a.asList()} ${a.toMutableList()}" }
    row("UInt toSet") { "${a.toSet()} ${a.toTypedArray().toList()}" }
    row("UInt contentToString") { a.contentToString() }
    row("UInt contentEquals") { "${a.contentEquals(u)} ${u.contentEquals(a)} ${a.toList() == u.toList()}" }
    row("UInt contentHash") { "${a.contentHashCode() == u.contentHashCode()} ${a.toList().hashCode() == u.toList().hashCode()}" }
    row("UInt sum") { "${a.sum()} ${a.sumOf { it.toLong() }}" }
    row("UInt compare") { "${a[0] > a[2]} ${a[0] == 4294967295u} ${a[0].compareTo(a[1]) > 0} ${a.maxOrNull()} ${a.minOrNull()}" }
    row("UInt joinToString") { a.joinToString("|") }
    row("UInt destructure") { run { val (x, y, z) = a; "$x $y $z" } }
    row("UInt in") { "${4294967295u in a} ${a.contains(2147483648u)} ${a.indexOf(4294967295u)} ${a.lastIndexOf(2147483648u)}" }
    row("UInt sorted") { "${a.sorted()} ${a.sortedDescending()} ${a.reversed()}" }
    row("UInt sortCopy") { run { val c = a.copyOf(); c.sort(); c.contentToString() } }
    row("UInt binarySearch") { run { val c = a.copyOf(); c.sort(); "${c.binarySearch(4294967295u)} ${c.binarySearch(1u)}" } }
    row("UInt hof") { "${a.map { it.toString() }} ${a.filter { it > 1u }} ${a.fold("") { s, e -> "$s$e;" }} ${a.any { it == 4294967295u }} ${a.count { it > 1u }}" }
    row("UInt generic") { run { val x: Any = a[0]; val l: List<Any> = a.toList(); "$x ${x.hashCode() == u[0].hashCode()} ${x == u[0]} ${l[0] == (u[0] as Any)} ${x is UInt}" } }
    row("UInt genericFun") { "${first(a[0])} ${first(a[1])}" }
    row("UInt copies") { "${a.copyOf().contentToString()} ${a.copyOfRange(0, 2).contentToString()} ${a.sliceArray(0..1).contentToString()} ${(a + 4294967295u).contentToString()}" }
    row("UInt string") { "${a[0].toString()} " + a[1] + " ${a[0].toLong()} ${a[0].toInt()}" }
    row("UInt lambda") { val read = { i: Int -> a[i] }; "${read(0)} ${read(1)}" }
    row("UInt suspend") { run0 { readSuspendUInt(a) } }
    row("UInt isCheck") { describe(a) }
    row("UInt withIndexDestructure") { var s = ""; for ((i, v) in a.withIndex()) s += "$i:${v.toString()};"; s }
    row("UInt vararg") { spreadUInt(*a) }
    row("UInt compound") { val c = intArrayOf(-1, -2147483647 - 1, 1).asUIntArray(); val old = c[0]++; val next = c[1]++; "$old ${c[0]} $next ${c[1]}" }
}

suspend fun readSuspendULong(a: ULongArray): String = "${a[0]} ${a.get(1)}"

fun spreadULong(vararg values: ULong): String = "${values[0]} ${values.joinToString()}"

fun probeULong() {
    val a = longArrayOf(-1L, -9223372036854775807L - 1L, 1L).asULongArray()
    val u = ulongArrayOf(18446744073709551615uL, 9223372036854775808uL, 1uL)
    row("ULong index") { "${a[0]} ${a[1]} ${a[2]}" }
    row("ULong get") { "${a.get(0)} ${a.elementAt(1)} ${a.getOrNull(0)} ${a.first()} ${a.last()} ${a.firstOrNull()}" }
    row("ULong forIn") { run { var s = ""; for (e in a) s += "$e,"; s } }
    row("ULong iterator") { run { val it = a.iterator(); var s = ""; while (it.hasNext()) s += "${it.next()},"; s } }
    row("ULong withIndex") { run { var s = ""; for ((i, e) in a.withIndex()) s += "$i=$e,"; s } }
    row("ULong toList") { "${a.toList()} ${a.asList()} ${a.toMutableList()}" }
    row("ULong toSet") { "${a.toSet()} ${a.toTypedArray().toList()}" }
    row("ULong contentToString") { a.contentToString() }
    row("ULong contentEquals") { "${a.contentEquals(u)} ${u.contentEquals(a)} ${a.toList() == u.toList()}" }
    row("ULong contentHash") { "${a.contentHashCode() == u.contentHashCode()} ${a.toList().hashCode() == u.toList().hashCode()}" }
    row("ULong sum") { "${a.sum()} ${a.sumOf { it.toLong() }}" }
    row("ULong compare") { "${a[0] > a[2]} ${a[0] == 18446744073709551615uL} ${a[0].compareTo(a[1]) > 0} ${a.maxOrNull()} ${a.minOrNull()}" }
    row("ULong joinToString") { a.joinToString("|") }
    row("ULong destructure") { run { val (x, y, z) = a; "$x $y $z" } }
    row("ULong in") { "${18446744073709551615uL in a} ${a.contains(9223372036854775808uL)} ${a.indexOf(18446744073709551615uL)} ${a.lastIndexOf(9223372036854775808uL)}" }
    row("ULong sorted") { "${a.sorted()} ${a.sortedDescending()} ${a.reversed()}" }
    row("ULong sortCopy") { run { val c = a.copyOf(); c.sort(); c.contentToString() } }
    row("ULong binarySearch") { run { val c = a.copyOf(); c.sort(); "${c.binarySearch(18446744073709551615uL)} ${c.binarySearch(1uL)}" } }
    row("ULong hof") { "${a.map { it.toString() }} ${a.filter { it > 1uL }} ${a.fold("") { s, e -> "$s$e;" }} ${a.any { it == 18446744073709551615uL }} ${a.count { it > 1uL }}" }
    row("ULong generic") { run { val x: Any = a[0]; val l: List<Any> = a.toList(); "$x ${x.hashCode() == u[0].hashCode()} ${x == u[0]} ${l[0] == (u[0] as Any)} ${x is ULong}" } }
    row("ULong genericFun") { "${first(a[0])} ${first(a[1])}" }
    row("ULong copies") { "${a.copyOf().contentToString()} ${a.copyOfRange(0, 2).contentToString()} ${a.sliceArray(0..1).contentToString()} ${(a + 18446744073709551615uL).contentToString()}" }
    row("ULong string") { "${a[0].toString()} " + a[1] + " ${a[0].toLong()} ${a[0].toInt()}" }
    row("ULong lambda") { val read = { i: Int -> a[i] }; "${read(0)} ${read(1)}" }
    row("ULong suspend") { run0 { readSuspendULong(a) } }
    row("ULong isCheck") { describe(a) }
    row("ULong withIndexDestructure") { var s = ""; for ((i, v) in a.withIndex()) s += "$i:${v.toString()};"; s }
    row("ULong vararg") { spreadULong(*a) }
    row("ULong compound") { val c = longArrayOf(-1L, -9223372036854775807L - 1L, 1L).asULongArray(); val old = c[0]++; val next = c[1]++; "$old ${c[0]} $next ${c[1]}" }
}

fun main() {
    probeUByte()
    probeUShort()
    probeUInt()
    probeULong()
}
