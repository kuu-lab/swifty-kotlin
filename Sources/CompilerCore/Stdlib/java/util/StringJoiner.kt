package java.util

public class StringJoiner(
    private val delimiter: String,
    private val prefix: String = "",
    private val suffix: String = ""
) {
    private val elements = ArrayList<String>()
    private var emptyValue: String? = null

    public fun add(newElement: String): StringJoiner {
        elements.add(newElement)
        return this
    }

    public fun add(newElement: CharSequence?): StringJoiner {
        elements.add(newElement?.toString() ?: "null")
        return this
    }

    public fun merge(other: StringJoiner): StringJoiner {
        if (other.elements.isEmpty()) return this
        val merged = if (other.elements.size == 1) {
            other.elements[0]
        } else {
            other.elements.joinToString(other.delimiter)
        }
        elements.add(merged)
        return this
    }

    public fun setEmptyValue(newEmptyValue: String): StringJoiner {
        emptyValue = newEmptyValue
        return this
    }

    public fun length(): Int {
        val isEmpty = elements.isEmpty()
        if (isEmpty) {
            val empty = emptyValue
            if (empty != null) return empty.length
        }
        var total = prefix.length.toLong()
        if (!isEmpty) {
            var first = true
            for (element in elements) {
                if (!first) total += delimiter.length.toLong()
                first = false
                total += element.length.toLong()
            }
        }
        total += suffix.length.toLong()
        return if (total <= Int.MAX_VALUE.toLong()) total.toInt() else toString().length
    }

    override fun toString(): String {
        if (elements.isEmpty()) return emptyValue ?: prefix + suffix
        val builder = StringBuilder()
        builder.append(prefix)
        var first = true
        for (element in elements) {
            if (!first) builder.append(delimiter)
            first = false
            builder.append(element)
        }
        builder.append(suffix)
        return builder.toString()
    }
}
