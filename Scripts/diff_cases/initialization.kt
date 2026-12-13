private val initializationEvents = mutableListOf<String>()

private fun recordInitialization(name: String): String {
    initializationEvents += name
    return name
}

private val firstValue = recordInitialization("first")
private val secondValue = recordInitialization("second")

private object InitializationHolder {
    val value = recordInitialization("object")
}

private val thirdValue = recordInitialization("third:${InitializationHolder.value}")

private val classInitializationEvents = mutableListOf<String>()

private open class InitializationBase {
    init { classInitializationEvents += "base" }
}

private class InitializationChild : InitializationBase() {
    init { classInitializationEvents += "child" }
}

private fun caseTopLevelInitialization(): String = listOf(firstValue, secondValue, thirdValue).joinToString("|")

private fun caseSuperclassInitializationOrder(): String {
    classInitializationEvents.clear()
    InitializationChild()
    return classInitializationEvents.joinToString(",")
}

fun main() {
    println("[top_level_initialization] ${caseTopLevelInitialization()}")
    println("[initialization_order] ${initializationEvents.joinToString(",")}")
    println("[superclass_initialization_order] ${caseSuperclassInitializationOrder()}")
}
