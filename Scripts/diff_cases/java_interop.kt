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

fun main() {
    println("[java_collection_sort] ${caseJavaCollectionSort()}")
    println("[int_stream_average_overflow] ${caseIntStreamAverageOverflow()}")
    println("[java_stream_pipeline_single_use] ${caseJavaStreamPipelineSingleUse()}")
}
