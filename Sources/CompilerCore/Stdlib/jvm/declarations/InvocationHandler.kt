package java.lang.reflect
class Method {
    external fun getName(): kotlin.String
    external fun getReturnType(): java.lang.Class<*>
    external fun getDefaultValue(): Any?
}
interface InvocationHandler { fun invoke(proxy: Any, method: Method, args: Array<Any?>?): Any? }
