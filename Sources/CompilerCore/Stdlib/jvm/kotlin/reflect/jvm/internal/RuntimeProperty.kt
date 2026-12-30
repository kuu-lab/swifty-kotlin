package kotlin.reflect.jvm.internal
import kotlin.jvm.internal.*
import kotlin.reflect.*
import kotlin.reflect.full.IllegalPropertyDelegateAccessException
import java.lang.IllegalAccessException
open class RuntimeProperty(owner: Any, name: String, signature: String, receiver: Any?, bound: Boolean): RuntimeCallable(owner, name, signature, receiver, bound), KProperty<Any?> {
    override open val getter: KProperty.Getter<Any?> get() = RuntimePropertyGetter(this)
    private val propertyNode: Proto get() = metadata.property(name)
    override val isLateinit: Boolean get() = (propertyNode.number(11) and 4096) != 0
    override val isConst: Boolean get() = (propertyNode.number(11) and 2048) != 0
    protected override fun resultType(): Proto = metadata.type(propertyNode, 3, 9)
    override val returnType: KType get() = RuntimeType(metadata, metadata.type(propertyNode, 3, 9), propertyNode.children(4))
    @OptIn(ExperimentalContextParameters::class)
    override val parameters: List<KParameter> get() {
        if (!isConst) {
            // Property metadata has its own receiver and context fields. Resolve
            // the getter by its actual JVM signature, not just the property name:
            // overloads can have distinct extension/context receiver shapes.
            val metadata = metadata
            for (declaration in metadata.properties()) {
                if (metadata.string(declaration.number(2)) != name ||
                    metadata.propertySignature(declaration, 3) != signatureString) continue
                val contexts = declaration.children(17)
                val hasExtension = declaration.has(5) || declaration.has(10)
                if (contexts.isEmpty() && !hasExtension) return super.parameters
                val getter = method as java.lang.reflect.Executable
                val instance = (getter.getModifiers() and 8) == 0
                val receiverCount = contexts.size + (if (hasExtension) 1 else 0)
                if (getter.getParameterTypes().size != receiverCount) return super.parameters
                val annotations = getter.getParameterAnnotations()
                val result = mutableListOf<KParameter>()
                if (instance && !bound) result.add(RuntimeParameter(this, 0, null, false, false, emptyList(), KParameter.Kind.INSTANCE))
                var index = 0
                for (parameter in contexts) {
                    result.add(RuntimeParameter(this, result.size, metadata.string(parameter.number(2)), false, false,
                        if (index < annotations.size) expandAnnotations(annotations[index]) else emptyList(), KParameter.Kind.CONTEXT))
                    index++
                }
                if (hasExtension && (!bound || instance)) {
                    result.add(RuntimeParameter(this, result.size, null, false, false,
                        if (index < annotations.size) expandAnnotations(annotations[index]) else emptyList(), KParameter.Kind.EXTENSION_RECEIVER))
                }
                return result
            }
            return super.parameters
        }
        if (bound || !metadata.isClass) return emptyList()
        return listOf(RuntimeParameter(this, 0, null, false, false, emptyList(), KParameter.Kind.INSTANCE))
    }
    override val annotations: List<Annotation> get() {
        val signature = metadata.propertySignature(propertyNode, 2)
        return if (signature.isEmpty()) emptyList() else visibleAnnotations(findMethod(ownerClass, signature))
    }
    fun readZero(): Any? = boxResult(callArray(arrayOf<Any?>(), true), metadata, metadata.type(propertyNode, 3, 9))
    fun readOne(receiver: Any?): Any? = boxResult(callArray(arrayOf(receiver), true), metadata, metadata.type(propertyNode, 3, 9))
    fun readTwo(receiver1: Any?, receiver2: Any?): Any? = callArray(arrayOf(receiver1, receiver2), true)
    private fun classCompanionFieldOwner(): Any? {
        if ((metadata.root.number(1) and 448) != 384) return null
        val outerName = __jvmClassName(ownerClass).substringBeforeLast("$")
        val outer = __jvmLoadClass(outerName, false, (ownerClass as java.lang.Class<*>).getClassLoader())
        return if ((__jvmClassModifiers(outer) and 512) == 0) outer else null
    }
    override fun callArray(args: Array<out Any?>, unwrapException: Boolean): Any? {
        if (signatureString == "<local>") throw UnsupportedOperationException("call/callBy are not supported for this declaration.")
        if (!isConst) {
            // Imported @JvmField members publish a field but no getter method;
            // read the field directly when the signature names no accessor.
            if (hasMethod(ownerClass, signatureString)) return super.callArray(args, unwrapException)
            val signature = propertyNode.child(100).child(1)
            val fieldName = if (signature.has(1)) metadata.string(signature.number(1)) else name
            for (field in (ownerClass as java.lang.Class<*>).getDeclaredFields()) {
                if ((field as java.lang.reflect.Field).getName() == fieldName) {
                    val isStatic = ((field as java.lang.reflect.Field).getModifiers() and 8) != 0
                    val arity = if (isStatic || bound) 0 else 1
                    if (args.size != arity) throw IllegalArgumentException("Callable expects $arity arguments, but ${args.size} were provided.")
                    __jvmSetAccessible(field, true)
                    val receiver = if (isStatic) null else if (bound) boundReceiver else args[0]
                    return boxResult((field as java.lang.reflect.Field).get(receiver), metadata, resultType())
                }
            }
            return super.callArray(args, unwrapException)
        }
        val outer = classCompanionFieldOwner()
        val arity = if (!bound && outer != null) 1 else 0
        if (args.size != arity) throw IllegalArgumentException("Callable expects $arity arguments, but ${args.size} were provided.")
        val fieldOwner = outer ?: ownerClass
        val signature = propertyNode.child(100).child(1)
        val fieldName = if (signature.has(1)) metadata.string(signature.number(1)) else name
        for (field in (fieldOwner as java.lang.Class<*>).getDeclaredFields()) {
            if ((field as java.lang.reflect.Field).getName() == fieldName && ((field as java.lang.reflect.Field).getModifiers() and 8) != 0) {
                __jvmSetAccessible(field, true)
                return boxResult((field as java.lang.reflect.Field).get(null), metadata, resultType())
            }
        }
        throw IllegalStateException("Missing reflected JVM const field: $fieldName")
    }
    private fun write(receiver: Any?, value: Any?) {
        val signature = metadata.propertySignature(propertyNode, 4)
        if (signature.isEmpty()) throw IllegalStateException("Property is immutable")
        val method = findMethod(ownerClass, signature)
        val types = (method as java.lang.reflect.Executable).getParameterTypes()
        if (((method as java.lang.reflect.Executable).getModifiers() and 8) != 0) {
            if (types.size == 1) invokeMethod(method, null, arrayOf(adaptArgument(value, types[0])))
            else invokeMethod(method, null, arrayOf(adaptArgument(receiver, types[0]), adaptArgument(value, types[1])))
        } else invokeMethod(method, receiver, arrayOf(adaptArgument(value, types[0])))
    }
    override fun callBy(args: Map<KParameter, Any?>): Any? {
        if (signatureString == "<local>") throw UnsupportedOperationException("call/callBy are not supported for this declaration.")
        return super.callBy(args)
    }
    fun writeZero(value: Any?) {
        if (signatureString == "<local>") throw UnsupportedOperationException("call/callBy are not supported for this declaration.")
        write(boundReceiver, value)
    }
    fun writeOne(receiver: Any?, value: Any?) { write(receiver, value) }
    fun delegateZero(): Any? = delegateFor(boundReceiver)

    fun delegateFor(receiver: Any?): Any? {
        if (signatureString == "<local>") return null
        val fieldName = name + "\$delegate"
        for (field in (ownerClass as java.lang.Class<*>).getDeclaredFields()) {
            if ((field as java.lang.reflect.Field).getName() == fieldName) {
                if (((field as java.lang.reflect.Field).getModifiers() and 1) == 0) {
                    throw IllegalPropertyDelegateAccessException(IllegalAccessException())
                }
                return (field as java.lang.reflect.Field).get(if (((field as java.lang.reflect.Field).getModifiers() and 8) != 0) null else receiver)
            }
        }
        return null
    }
}

internal fun propertyReference(owner: Any, name: String, signature: String, mutable: Boolean): KProperty1<Any?, Any?> = if (mutable) MutablePropertyReference1Impl(owner as java.lang.Class<*>, name, signature, 0) else PropertyReference1Impl(owner as java.lang.Class<*>, name, signature, 0)
