fun expression(mode: String): String {
    val value = object {
        val text = if (mode == "u") "a" else "b"
    }
    val suffix = if (mode == "v") "c" else "d"
    return value.text + suffix
}

fun initBlock(mode: String): String {
    val value = object {
        var text = ""

        init {
            text = if (mode == "u") "i" else "j"
        }
    }
    var result = ""
    for (index in 0 until 2) {
        result += if (index == 0) value.text else mode
    }
    return result
}

fun main() {
    for (mode in listOf("u", "v")) {
        println(expression(mode))
        println(initBlock(mode))
    }
}
