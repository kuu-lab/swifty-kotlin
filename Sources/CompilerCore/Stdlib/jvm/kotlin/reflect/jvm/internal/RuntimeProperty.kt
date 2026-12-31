package kotlin.reflect.jvm.internal
import kotlin.jvm.internal.*
import kotlin.reflect.*
import kotlin.reflect.full.IllegalPropertyDelegateAccessException
import java.lang.IllegalAccessException
open class RuntimeProperty(owner: Any, name: String, signature: String, receiver: Any?, bound: Boolean): RuntimeCallable(owner, name, signature, receiver, bound), KProperty<Any?> {
    override open val getter: KProperty.Getter<Any?> get() = RuntimePropertyGetter(this)
    private val propertyNode: Proto get() {
        val metadata = metadata
        return selectedProperty(metadata) ?: metadata.property(name)
    }

    private fun selectedProperty(metadata: RuntimeMetadata): Proto? {
        var selected: Proto? = null
        for (declaration in metadata.properties()) {
            if (metadata.string(declaration.number(2)) != name ||
                metadata.propertySignature(declaration, 3) != signatureString) continue
            if (selected != null) return null
            selected = declaration
        }
        return selected
    }

    // The JVM property signature extension can explicitly describe a field
    // without physical accessors. The synthesized reference signature is
    // still used for identity, not as evidence that a getter method exists.
    private fun accessorlessProperty(selected: Proto?): Proto? {
        val property = selected ?: return null
        val flags = property.number(11, 518)
        val visibility = flags and 14
        if ((flags and 2048) != 0 || (visibility != 0 && visibility != 4 && visibility != 6) ||
            property.has(5) || property.has(10) || property.children(17).isNotEmpty()) return null
        val signature = property.child(100)
        return if (signature.has(1) && !signature.has(3) && !signature.has(4)) property else null
    }

    private fun accessorlessField(metadata: RuntimeMetadata, property: Proto): java.lang.reflect.Field {
        val signature = property.child(100).child(1)
        val fieldName = if (signature.has(1)) metadata.string(signature.number(1)) else name
        val descriptor = if (signature.has(2)) metadata.string(signature.number(2)) else
            metadata.propertySignature(property, 3).substringAfter(")")
        val owner = ownerClass as java.lang.Class<*>
        val companion = metadata.isClass && (metadata.root.number(1) and 448) == 384
        val declaring = if (companion) owner.getDeclaringClass()
            ?: throw IllegalStateException("Missing declaring class for reflected companion") else null
        val relocated = declaring != null && (!declaring.isInterface() || (property.number(101) and 1) != 0)
        val fieldOwner = if (relocated) declaring!! else owner
        for (field in fieldOwner.getDeclaredFields()) {
            val modifiers = field.getModifiers()
            val visibility = modifiers and 7
            if (field.getName() == fieldName && classDescriptor(field.getType()) == descriptor &&
                (visibility == 1 || visibility == 4) && (!relocated || (modifiers and 8) != 0)) return field
        }
        throw IllegalStateException("Missing reflected JVM field: $fieldName:$descriptor")
    }

    private fun accessorlessArity(metadata: RuntimeMetadata, field: java.lang.reflect.Field): Int {
        val companion = metadata.isClass && (metadata.root.number(1) and 448) == 384
        return if (!bound && ((field.getModifiers() and 8) == 0 || companion)) 1 else 0
    }
    internal override fun callableModifiers(): RuntimeCallableModifiers = propertyModifiers(0)
    internal fun propertyModifiers(accessor: Int): RuntimeCallableModifiers {
        var declaring: Any? = ownerClass
        while (declaring != null) {
            val current = declaring!! as java.lang.Class<*>
            val property = matchingProperty(RuntimeMetadata(current))
            if (property != null) {
                val flags = property.number(11, property.number(1, 518))
                return kotlinCallableModifiers(if (accessor == 0) flags else property.number(accessor, flags), false)
            }
            val physical = declaredMethodOrNull(current, signatureString)
            if (physical != null) {
                return javaCallableModifiers((physical as java.lang.reflect.Executable).getModifiers(), false)
            }
            declaring = current.getSuperclass()
        }
        throw IllegalStateException("Missing reflected property: $signatureString")
    }

    override val isLateinit: Boolean get() = (propertyNode.number(11) and 4096) != 0
    override val isConst: Boolean get() = (propertyNode.number(11) and 2048) != 0
    protected override fun resultType(): Proto = metadata.type(propertyNode, 3, 9)
    override val returnType: KType get() {
        val metadata = metadata
        val declaration = selectedProperty(metadata) ?: metadata.property(name)
        return RuntimeType(metadata, metadata.type(declaration, 3, 9), declaration.children(4), declaration)
    }
    @OptIn(ExperimentalContextParameters::class)
    override val parameters: List<KParameter> get() {
        val metadata = metadata
        val selected = selectedProperty(metadata)
        if (accessorlessProperty(selected) != null || ((selected ?: metadata.property(name)).number(11) and 2048) != 0) {
            if (bound || !metadata.isClass) return emptyList()
            return listOf(RuntimeParameter(this, 0, null, false, false, emptyList(), KParameter.Kind.INSTANCE, RuntimeClassType(ownerClass, metadata)))
        }
        // Property metadata has its own receiver and context fields. Resolve
        // the getter by its actual JVM signature, not just the property name:
        // overloads can have distinct extension/context receiver shapes.
        val declaration = selected ?: return super.parameters
        val contexts = declaration.children(17)
        val hasExtension = declaration.has(5) || declaration.has(10)
        if (contexts.isEmpty() && !hasExtension) return super.parameters
        val getter = method as java.lang.reflect.Executable
        val instance = (getter.getModifiers() and 8) == 0
        val receiverCount = contexts.size + (if (hasExtension) 1 else 0)
        if (getter.getParameterTypes().size != receiverCount) return super.parameters
        val annotations = getter.getParameterAnnotations()
        val result = mutableListOf<KParameter>()
        val typeParameters = declaration.children(4)
        if (instance && !bound) result.add(RuntimeParameter(this, 0, null, false, false, emptyList(), KParameter.Kind.INSTANCE, RuntimeClassType(ownerClass, metadata)))
        var index = 0
        for (parameter in contexts) {
            result.add(RuntimeParameter(this, result.size, metadata.string(parameter.number(2)), false, false,
                if (index < annotations.size) expandAnnotations(annotations[index]) else emptyList(), KParameter.Kind.CONTEXT,
                RuntimeType(metadata, metadata.type(parameter, 3, 5, declaration), typeParameters, declaration)))
            index++
        }
        if (hasExtension && (!bound || instance)) {
            result.add(RuntimeParameter(this, result.size, null, false, false,
                if (index < annotations.size) expandAnnotations(annotations[index]) else emptyList(), KParameter.Kind.EXTENSION_RECEIVER,
                RuntimeType(metadata, metadata.type(declaration, 5, 10), typeParameters, declaration)))
        }
        return result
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
        val fieldMetadata = metadata
        val fieldProperty = accessorlessProperty(selectedProperty(fieldMetadata))
        if (fieldProperty != null) {
            val field = accessorlessField(fieldMetadata, fieldProperty)
            val arity = accessorlessArity(fieldMetadata, field)
            if (args.size != arity) throw IllegalArgumentException("Callable expects $arity arguments, but ${args.size} were provided.")
            val receiver = if ((field.getModifiers() and 8) != 0) null else if (bound) boundReceiver else args[0]
            __jvmSetAccessible(field, true)
            return boxResult(field.get(receiver), fieldMetadata, fieldMetadata.type(fieldProperty, 3, 9))
        }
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
    private fun write(receiver: Any?, value: Any?, hasReceiverArgument: Boolean) {
        val fieldMetadata = metadata
        val fieldProperty = accessorlessProperty(selectedProperty(fieldMetadata))
        if (fieldProperty != null) {
            val field = accessorlessField(fieldMetadata, fieldProperty)
            if ((fieldProperty.number(11, 518) and 256) == 0 || (field.getModifiers() and 16) != 0)
                throw IllegalStateException("Property is immutable")
            val arity = accessorlessArity(fieldMetadata, field)
            val supplied = if (hasReceiverArgument) 1 else 0
            if (supplied != arity) throw IllegalArgumentException("Callable expects $arity receiver arguments, but $supplied were provided.")
            __jvmSetAccessible(field, true)
            val owner = if ((field.getModifiers() and 8) != 0) null else receiver
            field.set(owner, adaptArgument(value, field.getType()))
            return
        }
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
        write(boundReceiver, value, false)
    }
    fun writeOne(receiver: Any?, value: Any?) { write(receiver, value, true) }
    fun writeTwo(receiver1: Any?, receiver2: Any?, value: Any?) {
        val declaring = metadata
        val property = selectedProperty(declaring) ?: throw IllegalStateException("Missing reflected property: $signatureString")
        if ((property.number(11, 518) and 256) == 0) throw IllegalStateException("Property is immutable")
        if (bound || !declaring.isClass || !(property.has(5) || property.has(10)) || property.children(17).isNotEmpty())
            throw IllegalArgumentException("Expected an unbound member extension property.")
        val setter = findMethod(ownerClass, declaring.propertySignature(property, 4))
        val types = (setter as java.lang.reflect.Executable).getParameterTypes()
        if (((setter as java.lang.reflect.Executable).getModifiers() and 8) != 0 || types.size != 2 ||
            !(ownerClass as java.lang.Class<*>).isInstance(receiver1))
            throw IllegalArgumentException("Invalid member extension setter receiver.")
        invokeMethod(setter, receiver1, arrayOf(adaptArgument(receiver2, types[0]), adaptArgument(value, types[1])))
    }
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

internal fun propertyReference(
    owner: Any, name: String, signature: String, mutable: Boolean, hasExtension: Boolean
): KProperty<Any?> {
    val declaring = owner as java.lang.Class<*>
    if (hasExtension) return if (mutable) MutablePropertyReference2Impl(declaring, name, signature, 0)
        else PropertyReference2Impl(declaring, name, signature, 0)
    return if (mutable) MutablePropertyReference1Impl(declaring, name, signature, 0)
        else PropertyReference1Impl(declaring, name, signature, 0)
}
