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

class MixedReceiverHost(private val label: String) {
    context(marker: String?, count: Int)
    fun Long.combine(extra: Int? = 42, vararg pieces: String): String =
        "$label:$marker:$count:$this:$extra:${pieces.joinToString("|")}"
}

private fun typedContextMemberExtension() {
    val function = MixedReceiverHost::class.memberExtensionFunctions.single()
    for (parameter in function.parameters) {
        println("T:${parameter.index}:${parameter.kind}:${parameter.name}:${parameter.type}:${parameter.isOptional}:${parameter.isVararg}")
    }
    val receiver = MixedReceiverHost("host")
    val explicit = function.call(receiver, null, 3, 17L, null, arrayOf("a", "b"))
    println(explicit)
    val p = function.parameters
    val omitted = function.callBy(mapOf(p[3] to 34L, p[2] to 5, p[1] to "ctx", p[0] to receiver))
    println(omitted)
}

@JvmInline
value class ExtensionCode(val raw: Int)

class ValueHost {
    context(contextName: String?)
    fun ExtensionCode.render(optional: String? = null): String =
        "${contextName}:$raw:${optional}"
}

private fun primitiveValueClassExtension() {
    val f = ValueHost::class.memberExtensionFunctions.single()
    for (parameter in f.parameters) {
        println("V:${parameter.index}:${parameter.kind}:${parameter.type}")
    }
    val p = f.parameters
    println(f.call(ValueHost(), "ctx", ExtensionCode(21), null))
    println(f.callBy(mapOf(p[0] to ValueHost(), p[1] to null, p[2] to ExtensionCode(34))))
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
    println(memberExtension.callBy(mapOf(
        memberExtension.parameters[0] to MemberExtensionHost(),
        memberExtension.parameters[1] to "x",
        memberExtension.parameters[2] to "!",
        memberExtension.parameters[4] to arrayOf("a", "b")
    )))
    val receiver = ParameterHost()
    setter.call(receiver, "updated")
    println(receiver.text)
    typedContextMemberExtension()
    primitiveValueClassExtension()
}
