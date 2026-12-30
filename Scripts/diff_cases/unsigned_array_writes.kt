@file:OptIn(ExperimentalUnsignedTypes::class)

import kotlin.random.Random
import kotlin.random.nextUBytes
import kotlin.uuid.ExperimentalUuidApi
import kotlin.uuid.Uuid

fun row(label: String, block: () -> String) {
    println("$label: " + try { block() } catch (e: Throwable) { "threw " + e::class.simpleName })
}

fun dumpUByte(vararg x: UByte): String = showUByte(x)

fun showUByte(a: UByteArray): String = "${a.contentToString()} ${a.asByteArray().toList()}"

fun probeUByte() {
    val w = ubyteArrayOf((255u).toUByte(), (128u).toUByte(), (1u).toUByte())
    val src = ubyteArrayOf((255u).toUByte(), (128u).toUByte(), (1u).toUByte())
    fun blank() = UByteArray(3)
    fun same(a: UByteArray) = "${showUByte(a)} ${a.contentEquals(w)} ${a.asByteArray().contentEquals(w.asByteArray())} ${a.contentHashCode() == w.contentHashCode()}"
    row("UByte factory") { same(ubyteArrayOf((255u).toUByte(), (128u).toUByte(), (1u).toUByte())) }
    row("UByte factory vars") { same(ubyteArrayOf(w[0], w[1], w[2])) }
    row("UByte factory spread") { same(ubyteArrayOf(*src)) }
    row("UByte factory mixed") { same(ubyteArrayOf(w[0], *ubyteArrayOf(w[1]), w[2])) }
    row("UByte vararg") { dumpUByte(w[0], w[1], w[2]) }
    row("UByte vararg spread") { dumpUByte(*src) }
    row("UByte vararg mixed") { dumpUByte(w[0], *ubyteArrayOf(w[1]), w[2]) }
    row("UByte ctor literal") { same(UByteArray(3) { w[it] }) }
    row("UByte ctor variable") { val f: (Int) -> UByte = { w[it] }; same(UByteArray(3, f)) }
    row("UByte index set") { val a = blank(); for (i in 0..2) a[i] = w[i]; same(a) }
    row("UByte call set") { val a = blank(); for (i in 0..2) a.set(i, w[i]); same(a) }
    row("UByte set via view") { val a = blank(); val v = a.asByteArray(); val s = src.asByteArray(); for (i in 0..2) v[i] = s[i]; same(a) }
    row("UByte increment") { val a = ubyteArrayOf((127u).toUByte()); val old = a[0]++; "$old ${showUByte(a)}" }
    row("UByte prefix") { val a = ubyteArrayOf((127u).toUByte()); val new = ++a[0]; "$new ${showUByte(a)}" }
    row("UByte decrement") { val a = ubyteArrayOf((0u).toUByte()); a[0]--; showUByte(a) }
    row("UByte fill") { val a = blank(); a.fill((128u).toUByte()); showUByte(a) }
    row("UByte copyInto") { val a = blank(); src.copyInto(a); same(a) }
    row("UByte copyOf") { same(src.copyOf()) }
    row("UByte copy of view") { same(src.asByteArray().copyOf().asUByteArray()) }
    row("UByte from list") { same(src.toList().toUByteArray()) }
    row("UByte from typed") { same(src.toTypedArray().toUByteArray()) }
    row("UByte from signed") { same(src.asByteArray().copyOf().toUByteArray()) }
    row("UByte to signed") { src.toByteArray().toList().toString() }
    row("UByte plus") { same(src.copyOfRange(0, 2) + w[2]) }
    row("UByte plus array") { same(src.copyOfRange(0, 1) + src.copyOfRange(1, 3)) }
    row("UByte copyOfRange") { same(src.copyOfRange(0, 3)) }
    row("UByte sliceArray") { same(src.sliceArray(0..2)) }
    row("UByte reversedArray") { same(src.reversedArray().reversedArray()) }
    row("UByte sortedArray") { showUByte(src.sortedArray()) }
    row("UByte value of a[i]++") { val a = ubyteArrayOf((127u).toUByte()); val x = a[0]++; val y = a[0]++; "$x $y ${x < y} ${x.toLong()} ${y.toLong()}" }
    row("UByte value of ++a[i]") { val a = ubyteArrayOf((127u).toUByte()); val y = ++a[0]; "$y ${y.toLong()} ${y == a[0]}" }
    row("UByte value after set") { val a = blank(); val v = w[0]; a.set(0, v); a[1] = v; "$v ${v.toLong()} ${v == a[0]} ${v == a[1]}" }
    row("UByte get") { "${w.get(0)} ${w.get(1)} ${w[1]}" }
    row("UByte search") { "${w.indexOf((128u).toUByte())} ${(128u).toUByte() in w} ${w.max()} ${w.min()} ${w.sum()}" }
    row("UByte lists") { "${w.toList()} ${w.sorted()} ${w.toList().maxOrNull()}" }
    row("UByte sort") { val a = src.copyOf(); a.sort(); showUByte(a) }
    row("UByte sortDescending") { val a = src.copyOf(); a.sortDescending(); showUByte(a) }
}

fun dumpUShort(vararg x: UShort): String = showUShort(x)

fun showUShort(a: UShortArray): String = "${a.contentToString()} ${a.asShortArray().toList()}"

fun probeUShort() {
    val w = ushortArrayOf((65535u).toUShort(), (32768u).toUShort(), (1u).toUShort())
    val src = ushortArrayOf((65535u).toUShort(), (32768u).toUShort(), (1u).toUShort())
    fun blank() = UShortArray(3)
    fun same(a: UShortArray) = "${showUShort(a)} ${a.contentEquals(w)} ${a.asShortArray().contentEquals(w.asShortArray())} ${a.contentHashCode() == w.contentHashCode()}"
    row("UShort factory") { same(ushortArrayOf((65535u).toUShort(), (32768u).toUShort(), (1u).toUShort())) }
    row("UShort factory vars") { same(ushortArrayOf(w[0], w[1], w[2])) }
    row("UShort factory spread") { same(ushortArrayOf(*src)) }
    row("UShort factory mixed") { same(ushortArrayOf(w[0], *ushortArrayOf(w[1]), w[2])) }
    row("UShort vararg") { dumpUShort(w[0], w[1], w[2]) }
    row("UShort vararg spread") { dumpUShort(*src) }
    row("UShort vararg mixed") { dumpUShort(w[0], *ushortArrayOf(w[1]), w[2]) }
    row("UShort ctor literal") { same(UShortArray(3) { w[it] }) }
    row("UShort ctor variable") { val f: (Int) -> UShort = { w[it] }; same(UShortArray(3, f)) }
    row("UShort index set") { val a = blank(); for (i in 0..2) a[i] = w[i]; same(a) }
    row("UShort call set") { val a = blank(); for (i in 0..2) a.set(i, w[i]); same(a) }
    row("UShort set via view") { val a = blank(); val v = a.asShortArray(); val s = src.asShortArray(); for (i in 0..2) v[i] = s[i]; same(a) }
    row("UShort increment") { val a = ushortArrayOf((32767u).toUShort()); val old = a[0]++; "$old ${showUShort(a)}" }
    row("UShort prefix") { val a = ushortArrayOf((32767u).toUShort()); val new = ++a[0]; "$new ${showUShort(a)}" }
    row("UShort decrement") { val a = ushortArrayOf((0u).toUShort()); a[0]--; showUShort(a) }
    row("UShort fill") { val a = blank(); a.fill((32768u).toUShort()); showUShort(a) }
    row("UShort copyInto") { val a = blank(); src.copyInto(a); same(a) }
    row("UShort copyOf") { same(src.copyOf()) }
    row("UShort copy of view") { same(src.asShortArray().copyOf().asUShortArray()) }
    row("UShort from list") { same(src.toList().toUShortArray()) }
    row("UShort from typed") { same(src.toTypedArray().toUShortArray()) }
    row("UShort from signed") { same(src.asShortArray().copyOf().toUShortArray()) }
    row("UShort to signed") { src.toShortArray().toList().toString() }
    row("UShort plus") { same(src.copyOfRange(0, 2) + w[2]) }
    row("UShort plus array") { same(src.copyOfRange(0, 1) + src.copyOfRange(1, 3)) }
    row("UShort copyOfRange") { same(src.copyOfRange(0, 3)) }
    row("UShort sliceArray") { same(src.sliceArray(0..2)) }
    row("UShort reversedArray") { same(src.reversedArray().reversedArray()) }
    row("UShort sortedArray") { showUShort(src.sortedArray()) }
    row("UShort value of a[i]++") { val a = ushortArrayOf((32767u).toUShort()); val x = a[0]++; val y = a[0]++; "$x $y ${x < y} ${x.toLong()} ${y.toLong()}" }
    row("UShort value of ++a[i]") { val a = ushortArrayOf((32767u).toUShort()); val y = ++a[0]; "$y ${y.toLong()} ${y == a[0]}" }
    row("UShort value after set") { val a = blank(); val v = w[0]; a.set(0, v); a[1] = v; "$v ${v.toLong()} ${v == a[0]} ${v == a[1]}" }
    row("UShort get") { "${w.get(0)} ${w.get(1)} ${w[1]}" }
    row("UShort search") { "${w.indexOf((32768u).toUShort())} ${(32768u).toUShort() in w} ${w.max()} ${w.min()} ${w.sum()}" }
    row("UShort lists") { "${w.toList()} ${w.sorted()} ${w.toList().maxOrNull()}" }
    row("UShort sort") { val a = src.copyOf(); a.sort(); showUShort(a) }
    row("UShort sortDescending") { val a = src.copyOf(); a.sortDescending(); showUShort(a) }
}

fun dumpUInt(vararg x: UInt): String = showUInt(x)

fun showUInt(a: UIntArray): String = "${a.contentToString()} ${a.asIntArray().toList()}"

fun probeUInt() {
    val w = uintArrayOf(4294967295u, 2147483648u, 1u)
    val src = uintArrayOf(4294967295u, 2147483648u, 1u)
    fun blank() = UIntArray(3)
    fun same(a: UIntArray) = "${showUInt(a)} ${a.contentEquals(w)} ${a.asIntArray().contentEquals(w.asIntArray())} ${a.contentHashCode() == w.contentHashCode()}"
    row("UInt factory") { same(uintArrayOf(4294967295u, 2147483648u, 1u)) }
    row("UInt factory vars") { same(uintArrayOf(w[0], w[1], w[2])) }
    row("UInt factory spread") { same(uintArrayOf(*src)) }
    row("UInt factory mixed") { same(uintArrayOf(w[0], *uintArrayOf(w[1]), w[2])) }
    row("UInt vararg") { dumpUInt(w[0], w[1], w[2]) }
    row("UInt vararg spread") { dumpUInt(*src) }
    row("UInt vararg mixed") { dumpUInt(w[0], *uintArrayOf(w[1]), w[2]) }
    row("UInt ctor literal") { same(UIntArray(3) { w[it] }) }
    row("UInt ctor variable") { val f: (Int) -> UInt = { w[it] }; same(UIntArray(3, f)) }
    row("UInt index set") { val a = blank(); for (i in 0..2) a[i] = w[i]; same(a) }
    row("UInt call set") { val a = blank(); for (i in 0..2) a.set(i, w[i]); same(a) }
    row("UInt set via view") { val a = blank(); val v = a.asIntArray(); val s = src.asIntArray(); for (i in 0..2) v[i] = s[i]; same(a) }
    row("UInt increment") { val a = uintArrayOf((2147483647u).toUInt()); val old = a[0]++; "$old ${showUInt(a)}" }
    row("UInt prefix") { val a = uintArrayOf((2147483647u).toUInt()); val new = ++a[0]; "$new ${showUInt(a)}" }
    row("UInt decrement") { val a = uintArrayOf((0u).toUInt()); a[0]--; showUInt(a) }
    row("UInt fill") { val a = blank(); a.fill(2147483648u); showUInt(a) }
    row("UInt copyInto") { val a = blank(); src.copyInto(a); same(a) }
    row("UInt copyOf") { same(src.copyOf()) }
    row("UInt copy of view") { same(src.asIntArray().copyOf().asUIntArray()) }
    row("UInt from list") { same(src.toList().toUIntArray()) }
    row("UInt from typed") { same(src.toTypedArray().toUIntArray()) }
    row("UInt from signed") { same(src.asIntArray().copyOf().toUIntArray()) }
    row("UInt to signed") { src.toIntArray().toList().toString() }
    row("UInt plus") { same(src.copyOfRange(0, 2) + w[2]) }
    row("UInt plus array") { same(src.copyOfRange(0, 1) + src.copyOfRange(1, 3)) }
    row("UInt copyOfRange") { same(src.copyOfRange(0, 3)) }
    row("UInt sliceArray") { same(src.sliceArray(0..2)) }
    row("UInt reversedArray") { same(src.reversedArray().reversedArray()) }
    row("UInt sortedArray") { showUInt(src.sortedArray()) }
    row("UInt value of a[i]++") { val a = uintArrayOf((2147483647u).toUInt()); val x = a[0]++; val y = a[0]++; "$x $y ${x < y} ${x.toLong()} ${y.toLong()}" }
    row("UInt value of ++a[i]") { val a = uintArrayOf((2147483647u).toUInt()); val y = ++a[0]; "$y ${y.toLong()} ${y == a[0]}" }
    row("UInt value after set") { val a = blank(); val v = w[0]; a.set(0, v); a[1] = v; "$v ${v.toLong()} ${v == a[0]} ${v == a[1]}" }
    row("UInt get") { "${w.get(0)} ${w.get(1)} ${w[1]}" }
    row("UInt search") { "${w.indexOf(2147483648u)} ${2147483648u in w} ${w.max()} ${w.min()} ${w.sum()}" }
    row("UInt lists") { "${w.toList()} ${w.sorted()} ${w.toList().maxOrNull()}" }
    row("UInt sort") { val a = src.copyOf(); a.sort(); showUInt(a) }
    row("UInt sortDescending") { val a = src.copyOf(); a.sortDescending(); showUInt(a) }
}

fun probeAdd() {
    row("UInt plusAssign value") { val a = uintArrayOf(2147483647u); val d = 1u; a[0] += d; val x = a[0]; "$x ${x.toLong()} $d" }
    row("UInt plusAssign") { val a = uintArrayOf(2147483647u, 4294967295u); a[0] += 1u; a[1] += 2u; showUInt(a) }
}

@OptIn(ExperimentalUuidApi::class, ExperimentalStdlibApi::class)
fun probeFilled() {
    fun show(label: String, a: UByteArray, same: UByteArray) = row(label) { "${a.contentToString()} ${a.asByteArray().toList()} ${a.contentEquals(same)}" }
    val expected = ubyteArrayOf((0xC3u).toUByte(), (0xBFu).toUByte())
    show("encodeToByteArray view", "\u00ff".encodeToByteArray().asUByteArray(), expected)
    show("hexToUByteArray", "c3bf".hexToUByteArray(), expected)
    val id = Uuid.fromUByteArray(UByteArray(16) { (255 - it).toUByte() })
    show("Uuid toUByteArray", id.toUByteArray(), UByteArray(16) { (255 - it).toUByte() })
    row("Random nextUBytes") { val a = Random(7).nextUBytes(64); val s = a.asByteArray(); "${a.all { it.toInt() in 0..255 }} ${s.all { it.toInt() in -128..127 }} ${a.contentEquals(a.toList().toUByteArray())}" }
    row("Random nextUBytes into") { val a = UByteArray(64); Random(7).nextUBytes(a); "${a.contentEquals(Random(7).nextUBytes(64))} ${a.asByteArray().all { it.toInt() in -128..127 }}" }
}

fun probeViews() {
    val v = ubyteArrayOf(255u, 128u, 1u).asByteArray()
    println("${v[0]} ${v[1]} ${v.toList()} ${v[0] == (-1).toByte()} ${v.sum()}")
    val s = ushortArrayOf(65535u, 32768u).asShortArray(); println("${s[0]} ${s[1]} ${s.toList()}")
    val i = uintArrayOf(UInt.MAX_VALUE, 2147483648u).asIntArray(); println("${i[0]} ${i[1]} ${i.toList()}")
}

@OptIn(ExperimentalUuidApi::class)
fun probeUuid() {
    for (size in listOf(0, 1, 15, 16, 17, 31, 32, 33, 65)) {
        for (name in listOf("signed", "unsigned")) {
            val u = UByteArray(size) { (255 - it).toUByte() }
            println("$size $name " + try {
                if (name == "signed") Uuid.fromByteArray(u.asByteArray()).toString() else Uuid.fromUByteArray(u).toString()
            } catch (e: IllegalArgumentException) { e.message })
        }
    }
}

fun main() {
    probeUByte()
    probeUShort()
    probeUInt()
    probeAdd()
    probeViews()
    probeFilled()
    probeUuid()
}
