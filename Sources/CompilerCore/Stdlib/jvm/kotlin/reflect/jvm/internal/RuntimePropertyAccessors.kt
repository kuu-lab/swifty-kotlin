package kotlin.reflect.jvm.internal

import kotlin.reflect.*
import kotlin.jvm.internal.*

internal open class RuntimePropertyGetter(protected val owner: RuntimeProperty): KProperty.Getter<Any?> {
    override val property: KProperty<Any?> get() = owner
    override val name: String get() = "<get-" + owner.name + ">"
    override val parameters: List<KParameter> get() = owner.parameters
    override val returnType: KType get() = owner.returnType
    override val annotations: List<Annotation> get() = owner.annotations
    override val typeParameters: List<KTypeParameter> get() = emptyList()
    override val isSuspend: Boolean get() = false
    override val isInline: Boolean get() = false
    override val isOperator: Boolean get() = false
    override val isInfix: Boolean get() = false
    override val isExternal: Boolean get() = false
    override fun call(vararg args: Any?): Any? = owner.callArray(args)
    override fun callBy(args: Map<KParameter, Any?>): Any? = owner.callBy(args)
}

internal class RuntimeProperty1Getter(owner: RuntimeProperty): RuntimePropertyGetter(owner), KProperty1.Getter<Any?, Any?> {
    override fun invoke(receiver: Any?): Any? {
        val reference = owner as? KProperty1<Any?, Any?>
        if (reference != null) return reference.get(receiver)
        return owner.readOne(receiver)
    }
}

internal class RuntimeProperty2Getter(owner: RuntimeProperty): RuntimePropertyGetter(owner), KProperty2.Getter<Any?, Any?, Any?> {
    // Route through the reference's own `get` so argless `PropertyReference2`
    // subclasses with a custom `get` work; only use the reflective read for a
    // non-KProperty2 owner. No Elvis: a null `get` result is a real value, not
    // a reason to run the getter twice.
    override fun invoke(receiver1: Any?, receiver2: Any?): Any? {
        val reference = owner as? KProperty2<Any?, Any?, Any?>
        if (reference != null) return reference.get(receiver1, receiver2)
        return owner.readTwo(receiver1, receiver2)
    }
}

internal class RuntimeProperty0Getter(private val owner: RuntimeProperty): KProperty0.Getter<Any?> {
    override val property: KProperty<Any?> get() = owner
    override val name: String get() = "<get-" + owner.name + ">"
    override val parameters: List<KParameter> get() = owner.parameters
    override val returnType: KType get() = owner.returnType
    override val annotations: List<Annotation> get() = owner.annotations
    override val typeParameters: List<KTypeParameter> get() = emptyList()
    override val isSuspend: Boolean get() = false
    override val isInline: Boolean get() = false
    override val isOperator: Boolean get() = false
    override val isInfix: Boolean get() = false
    override val isExternal: Boolean get() = false
    override fun call(vararg args: Any?): Any? = owner.callArray(args)
    override fun callBy(args: Map<KParameter, Any?>): Any? = owner.callBy(args)
    override fun invoke(): Any? = owner.readZero()
}

internal class RuntimeProperty0Setter(private val owner: RuntimeProperty): KMutableProperty0.Setter<Any?> {
    override val property: KProperty<Any?> get() = owner
    override val name: String get() = "<set-" + owner.name + ">"
    override val parameters: List<KParameter> get() = listOf(RuntimeParameter(owner, 0, null, false, false, emptyList(), KParameter.Kind.VALUE, owner.returnType))
    override val returnType: KType get() = RuntimeClassType(__jvmClassOf(Unit))
    override val annotations: List<Annotation> get() = emptyList()
    override val typeParameters: List<KTypeParameter> get() = emptyList()
    override val isSuspend: Boolean get() = false
    override val isInline: Boolean get() = false
    override val isOperator: Boolean get() = false
    override val isInfix: Boolean get() = false
    override val isExternal: Boolean get() = false
    override fun call(vararg args: Any?) {
        if (args.size != 1) throw IllegalArgumentException("Setter expects one argument.")
        owner.writeZero(args[0])
    }
    override fun callBy(args: Map<KParameter, Any?>) {
        val parameter = parameters[0]
        if (!args.containsKey(parameter)) throw IllegalArgumentException("Missing setter argument.")
        owner.writeZero(args[parameter])
    }
    override fun invoke(value: Any?) { owner.writeZero(value) }
}

internal class RuntimeProperty1Setter(private val owner: RuntimeProperty): KMutableProperty1.Setter<Any?, Any?> {
    override val property: KProperty<Any?> get() = owner
    override val name: String get() = "<set-" + owner.name + ">"
    override val parameters: List<KParameter> get() {
        val result = owner.parameters.toMutableList()
        result.add(RuntimeParameter(owner, result.size, null, false, false, emptyList(), KParameter.Kind.VALUE, owner.returnType))
        return result
    }
    override val returnType: KType get() = RuntimeClassType(__jvmClassOf(Unit))
    override val annotations: List<Annotation> get() = emptyList()
    override val typeParameters: List<KTypeParameter> get() = emptyList()
    override val isSuspend: Boolean get() = false
    override val isInline: Boolean get() = false
    override val isOperator: Boolean get() = false
    override val isInfix: Boolean get() = false
    override val isExternal: Boolean get() = false
    override fun invoke(receiver: Any?, value: Any?) {
        val reference = owner as? KMutableProperty1<Any?, Any?>
        if (reference != null) reference.set(receiver, value)
        else owner.writeOne(receiver, value)
    }
    override fun call(vararg args: Any?) {
        if (args.size != 2) throw IllegalArgumentException("Setter expects two arguments.")
        owner.writeOne(args[0], args[1])
    }
    override fun callBy(args: Map<KParameter, Any?>) {
        val parameters = parameters
        if (parameters.size != 2 || !args.containsKey(parameters[0]) || !args.containsKey(parameters[1])) {
            throw IllegalArgumentException("Missing setter arguments.")
        }
        owner.writeOne(args[parameters[0]], args[parameters[1]])
    }
}

internal class RuntimeProperty2Setter(private val owner: MutablePropertyReference2) : KMutableProperty2.Setter<Any?, Any?, Any?> {
    override val property: KProperty<Any?> get() = owner
    override val name: String get() = "<set-" + owner.name + ">"
    override val parameters: List<KParameter> get() {
        val result = owner.parameters.toMutableList()
        result.add(RuntimeParameter(owner, result.size, null, false, false, emptyList(), KParameter.Kind.VALUE, owner.returnType))
        return result
    }
    override val returnType: KType get() = RuntimeClassType(__jvmClassOf(Unit))
    override val annotations: List<Annotation> get() = emptyList()
    override val typeParameters: List<KTypeParameter> get() = emptyList()
    override val isSuspend: Boolean get() = false
    override val isInline: Boolean get() = false
    override val isOperator: Boolean get() = false
    override val isInfix: Boolean get() = false
    override val isExternal: Boolean get() = false
    override fun invoke(receiver1: Any?, receiver2: Any?, value: Any?) {
        owner.set(receiver1, receiver2, value)
    }
    override fun call(vararg args: Any?) {
        if (args.size != 3) throw IllegalArgumentException("Setter expects three arguments.")
        owner.set(args[0], args[1], args[2])
    }
    override fun callBy(args: Map<KParameter, Any?>) {
        val parameters = parameters
        if (parameters.size != 3 || !args.containsKey(parameters[0]) ||
            !args.containsKey(parameters[1]) || !args.containsKey(parameters[2])) {
            throw IllegalArgumentException("Missing setter arguments.")
        }
        owner.set(args[parameters[0]], args[parameters[1]], args[parameters[2]])
    }
}
