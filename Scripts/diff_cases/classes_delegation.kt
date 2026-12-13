private interface TextSource {
    val text: String
    fun render(): String = "[$text]"
}

private class PlainText(override val text: String) : TextSource

private class PrefixedText(
    private val prefix: String,
    private val delegate: TextSource,
) : TextSource by delegate {
    override val text: String
        get() = "$prefix:${delegate.text}"
}

fun caseClassDelegation(): String {
    val source: TextSource = PrefixedText("outer", PlainText("inner"))
    return "${source.text}|${source.render()}"
}

fun caseLocalClassCapture(): String {
    var value = 4
    class Capture {
        fun read(): Int = value
    }

    val capture = Capture()
    value += 3
    return capture.read().toString()
}

fun caseLocalSubclassInheritedCapture(): String {
    val text = "captured"
    open class LocalBase {
        fun read(): String = text
    }
    class LocalDerived : LocalBase()
    return LocalDerived().read()
}

fun main() {
    println("[class_delegation] ${caseClassDelegation()}")
    println("[local_class_capture] ${caseLocalClassCapture()}")
    println("[local_subclass_inherited_capture] ${caseLocalSubclassInheritedCapture()}")
}
