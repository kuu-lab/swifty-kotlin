import java.util.ArrayList
import java.util.Collections
import java.util.stream.IntStream

fun caseJavaCollectionSort(): String {
    val values = ArrayList<Int>()
    values.add(3)
    values.add(1)
    values.add(2)
    Collections.sort(values)
    return "${values.joinToString(",")}|${values.javaClass.simpleName}"
}

private class CopyList<E>(initial: Collection<E>) : ArrayList<E>(initial)
private class CopyLinkedSet<E>(initial: Collection<E>) : LinkedHashSet<E>(initial)
private class CopyTreeSet<E : Comparable<E>>(initial: Collection<E>) : java.util.TreeSet<E>(initial)
private class CopyHashMap<K, V>(initial: Map<K, V>) : HashMap<K, V>(initial)
private class CopyLinkedMap<K, V>(initial: Map<K, V>) : LinkedHashMap<K, V>(initial)

private fun caseCollectionCopyConstructorDelegation() {
    val list = CopyList(listOf("a", "b"))
    println(list.size)
    println(list[1])
    list.add("c")
    println(list.size)

    val set = CopyLinkedSet(listOf("x", "y"))
    println(set.size)
    println(set.contains("y"))

    val tree = CopyTreeSet(listOf("b", "a"))
    println(tree.size)
    println(tree.first())

    val map = CopyHashMap(mapOf("k" to 1, "j" to 2))
    println(map.size)
    println(map["j"])
    map["i"] = 3
    println(map.size)

    val linkedMap = CopyLinkedMap(mapOf("m" to 4))
    println(linkedMap.size)
    println(linkedMap["m"])
}

fun caseIntStreamAverageOverflow(): String {
    val maximumAverage = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).average().getAsDouble()
    val wrappedSum = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).sum()
    val minimumAverage = IntStream.of(Int.MIN_VALUE, Int.MIN_VALUE).average().getAsDouble()
    val mixedAverage = IntStream.of(Int.MAX_VALUE, Int.MIN_VALUE).average().getAsDouble()
    return "$maximumAverage|$wrappedSum|$minimumAverage|$mixedAverage"
}

fun caseJavaStreamPipelineSingleUse(): String {
    val stream = IntStream.of(1, 2, 2, 3).mapToObj { "value$it" }.distinct()
    val result = stream.toList().joinToString(",")
    val secondUse = try {
        stream.count().toString()
    } catch (failure: IllegalStateException) {
        failure.javaClass.simpleName
    }
    return "$result|$secondUse"
}

private fun caseJavaLangWrapperStaticSurface() {
    println("[java_lang_wrapper_static_surface]")
    println(java.lang.Float.parseFloat("1.5"))
    println(java.lang.Float.toHexString(1.5F))
    println(java.lang.Float.toHexString(Float.MIN_VALUE))
    println(java.lang.Float.toHexString(-0.0F))

    println(java.lang.Boolean.parseBoolean("TrUe"))
    println(java.lang.Boolean.parseBoolean("yes"))
    println(java.lang.Boolean.hashCode(true))

    println(java.lang.Byte.parseByte("5"))
    println(java.lang.Byte.parseByte("7f", 16))
    println(java.lang.Byte.toUnsignedInt((-1).toByte()))

    println(java.lang.Short.parseShort("5"))
    println(java.lang.Short.parseShort("7fff", 16))
    println(java.lang.Short.toUnsignedInt((-1).toShort()))

    println(java.lang.Integer.toHexString(255))
    println(java.lang.Integer.toHexString(-1))
    println(java.lang.Integer.toUnsignedLong(-1))
    println(java.lang.Integer.hashCode(-1))
    println(java.lang.Integer.sum(20, 22))

    println(java.lang.Double.toHexString(1.5))
    println(java.lang.Double.toHexString(-0.0))
    println(java.lang.Double.hashCode(1.5))

    println(java.lang.Long.toHexString(255L))
    println(java.lang.Long.toHexString(-1L))
    println(java.lang.Long.hashCode(-1L))
}

fun main() {
    caseJavaLangWrapperStaticSurface()
    println("[java_collection_sort] ${caseJavaCollectionSort()}")
    println("[int_stream_average_overflow] ${caseIntStreamAverageOverflow()}")
    println("[java_stream_pipeline_single_use] ${caseJavaStreamPipelineSingleUse()}")
    println("[collection_copy_constructor_delegation]")
    caseCollectionCopyConstructorDelegation()
}
