package kotlin.reflect.jvm.internal
import kotlin.jvm.internal.*
import kotlin.reflect.KClass
import kotlin.jvm.getJavaClass
internal fun constructAnnotation(type: Any, arguments: Map<String, Any?>): Any {
    val values = mutableMapOf<String, Any?>()
    for (method in (type as java.lang.Class<*>).getDeclaredMethods()) {
        val name = (method as java.lang.reflect.Method).getName()
        val value = if (arguments.containsKey(name)) arguments[name] else (method as java.lang.reflect.Method).getDefaultValue()
        if (value == null) throw IllegalArgumentException("Missing annotation argument: $name")
        val resultType = (method as java.lang.reflect.Method).getReturnType()
        values[name] = if (value is KClass<*>) getJavaClass(value)
        else if (value is Array<*> && (resultType as java.lang.Class<*>).isArray() && __jvmClassName((resultType as java.lang.Class<*>).getComponentType()!!) == "java.lang.Class") {
            val classes = arrayOfNulls<java.lang.Class<*>>(value.size)
            var index = 0
            while (index < value.size) {
                val element = value[index]
                classes[index] = if (element is KClass<*>) getJavaClass(element) else element as java.lang.Class<*>
                index++
            }
            classes
        } else value
    }
    return __jvmProxy((type as java.lang.Class<*>).getClassLoader(), arrayOf(type as java.lang.Class<*>), AnnotationHandler(type, values))
}
private class AnnotationHandler(private val type: Any, private val values: Map<String, Any?>): java.lang.reflect.InvocationHandler {
    override fun invoke(proxy: Any, method: java.lang.reflect.Method, args: Array<Any?>?): Any? {
        val name = (method as java.lang.reflect.Method).getName()
        if (name == "annotationType") return type
        if (name == "equals") {
            val other = args!![0]
            if (other == null || !(type as java.lang.Class<*>).isInstance(other)) return false
            for (member in (type as java.lang.Class<*>).getDeclaredMethods()) {
                __jvmSetAccessible(member, true)
                if (!__jvmDeepEquals(values[(member as java.lang.reflect.Method).getName()], invokeMethod(member, other, arrayOf<Any?>()))) return false
            }
            return true
        }
        if (name == "hashCode") {
            var hash = 0
            for (member in (type as java.lang.Class<*>).getDeclaredMethods()) {
                val memberName = (member as java.lang.reflect.Method).getName()
                hash += (127 * memberName.hashCode()) xor (__jvmDeepHash(arrayOf(values[memberName])) - 31)
            }
            return hash
        }
        if (name == "toString") {
            val result = StringBuilder("@" + __jvmClassName(type) + "(")
            var first = true
            for (member in (type as java.lang.Class<*>).getDeclaredMethods()) {
                if (!first) result.append(", ")
                first = false
                val memberName = (member as java.lang.reflect.Method).getName()
                result.append(memberName); result.append("=")
                val value = values[memberName]
                if (value is String) { result.append('"'); result.append(value); result.append('"') }
                else {
                    val rendered = __jvmDeepString(arrayOf(value))
                    result.append(rendered.substring(1, rendered.length - 1))
                }
            }
            result.append(")")
            return result.toString()
        }
        return values[name]
    }
}
