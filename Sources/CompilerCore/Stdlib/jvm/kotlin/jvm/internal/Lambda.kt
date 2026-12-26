package kotlin.jvm.internal

public interface FunctionBase<out R>: kotlin.Function<R> { public val arity: Int }

public abstract class Lambda<out R>(override val arity: Int): FunctionBase<R>, java.io.Serializable {
    override fun toString(): String {
        val interfaces = (__jvmClassOf(this) as java.lang.Class<*>).getGenericInterfaces()
        return interfaces[0].toString().removePrefix("kotlin.jvm.functions.")
    }
}
