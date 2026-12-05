import kotlin.reflect.full.memberExtensionFunctions

fun String.decorate(prefix: String = ">", vararg suffixes: String): String =
    prefix + this + suffixes.joinToString()

class ParameterHost {
    var text: String = ""
        set(customName) { field = customName }
}

class MemberExtensionHost {
    context(suffix: String)
    fun String.decorateMember(prefix: String = ">", vararg suffixes: String): String =
        prefix + this + suffixes.joinToString() + suffix
}

fun main() {
    val extension = String::decorate
    for (parameter in extension.parameters) {
        println("E:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
    }
    val memberExtension = MemberExtensionHost::class.memberExtensionFunctions.single()
    for (parameter in memberExtension.parameters) {
        println("M:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
    }
    val setter = ParameterHost::text.setter
    for (parameter in setter.parameters) {
        println("S:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
    }
    println(extension.callBy(mapOf(
        extension.parameters[0] to "x",
        extension.parameters[2] to arrayOf("a", "b")
    )))
    println(memberExtension.call(MemberExtensionHost(), "x", "!", ">", arrayOf("a", "b")))
    val receiver = ParameterHost()
    setter.call(receiver, "updated")
    println(receiver.text)
}
