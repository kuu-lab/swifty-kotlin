import kotlin.sequences.associate as seqAssociate
import kotlin.sequences.associateWith as seqAssociateWith
import kotlin.sequences.associateWith
import kotlin.sequences.associateWithTo as seqAssociateWithTo
import kotlin.sequences.first as seqFirst
import kotlin.sequences.firstOrNull as seqFirstOrNull
import kotlin.sequences.firstNotNullOf as seqFirstNotNullOf
import kotlin.sequences.firstNotNullOfOrNull as seqFirstNotNullOfOrNull

fun <T> identity(values: Sequence<T>): Map<T, T> =
    values.seqAssociateWith(valueSelector = { it })

private fun sequenceAssociations() {
    println(sequenceOf(1).seqAssociate(transform = { it to it + 1 }))
    println(sequenceOf(1).associateWith(valueSelector = { it + 1 }))
    println(identity(sequenceOf<String?>(null, "a", null)))
    val destination = mutableMapOf<Any?, Any?>("seed" to -1)
    println(sequenceOf(1, 1).seqAssociateWithTo(destination, valueSelector = { it + 1 }) === destination)
    println(destination)
    println(emptySequence<Int>().seqAssociateWith(valueSelector = { it + 1 }))
    println(listOf(1).associate { it to it + 2 })
}

fun pick(): Int { sequenceOf(1).seqFirst { if (it > 0) return it; false }; return -1 }
fun pickOrNull(): Int { sequenceOf(2).seqFirstOrNull { if (it > 0) return it; false }; return -1 }
fun pickNotNull(): Int { sequenceOf(3).seqFirstNotNullOf<Int, Int> { if (it > 0) return it; null }; return -1 }
fun pickNotNullOrNull(): Int { sequenceOf(4).seqFirstNotNullOfOrNull { if (it > 0) return it; null }; return -1 }
fun <T> first(values: Sequence<T>): T = values.seqFirst()
fun transformed(values: Sequence<Int>): String =
    values.seqFirstNotNullOf { if (it == 2) "hit" else null }
private fun sequenceFirst() {
    println(sequenceOf(1, 2).map {
        if (it == 2) throw IllegalStateException("suffix")
        it
    }.seqFirstNotNullOf { it })
    val iterator = listOf(1, 2).iterator()
    println(iterator.asSequence().seqFirstNotNullOfOrNull { it })
    println(iterator.next())
    println(first(sequenceOf<String?>(null, "tail")))
    println(generateSequence(7) { it }.seqFirst())
    println(pick())
    println(pickOrNull())
    println(pickNotNull())
    println(pickNotNullOrNull())
    println(transformed(sequenceOf(1, 2, 3)))
}

fun main() {
    println("[associations]")
    sequenceAssociations()
    println("[first_and_short_circuit]")
    sequenceFirst()
}
