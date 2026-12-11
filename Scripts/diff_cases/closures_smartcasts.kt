private class ClosureSubject(val name: String)

fun caseSmartCastCapture(): String {
    val subject: Any? = ClosureSubject("capture")
    return if (subject is ClosureSubject) {
        val readName = { subject.name }
        "${readName()}|${readName().length}"
    } else {
        "missing"
    }
}

fun caseMutableClosureCapture(): String {
    var count = 1
    val add: (Int) -> Int = { amount ->
        count += amount
        count
    }
    val first = add(2)
    val second = add(3)
    return "$first|$second|$count"
}

fun main() {
    println("[smartcast_capture] ${caseSmartCastCapture()}")
    println("[mutable_capture] ${caseMutableClosureCapture()}")
}
