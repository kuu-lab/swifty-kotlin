package kotlin.reflect.jvm.internal
import kotlin.jvm.internal.*
import kotlin.reflect.*

internal class RuntimeType(
    private val metadata: RuntimeMetadata,
    private val type: Proto,
    private val parameters: List<Proto>,
    private val typeTableOwner: Proto?
): KType {
    constructor(metadata: RuntimeMetadata, type: Proto, parameters: List<Proto> = emptyList()) :
        this(metadata, type, parameters, null)
    internal val hasTypeArguments: Boolean get() = type.children(2).isNotEmpty()
    override val annotations: List<Annotation> get() = emptyList()
    override val isMarkedNullable: Boolean get() = type.number(3) != 0
    override val classifier: KClassifier? get() {
        if (type.has(6)) {
            return ClassReference(loadMetadataType(metadata.string(type.number(6)), metadata.owner) as java.lang.Class<Any>)
        }
        if (type.has(7) || type.has(9)) {
            // Own metadata can use parameter IDs; official Kotlin also
            // encodes references by type_parameter_name. Respect the nearest
            // callable parameter scope before falling back to the class.
            fun matches(parameter: Proto): Boolean = if (type.has(7)) {
                parameter.number(1) == type.number(7)
            } else {
                metadata.string(parameter.number(2)) == metadata.string(type.number(9))
            }
            val node = parameters.firstOrNull { matches(it) }
            if (node != null) return RuntimeTypeParameter(metadata, node, parameters, typeTableOwner)
            if (metadata.isClass) {
                val classParameters = metadata.root.children(5)
                val classParameter = classParameters.firstOrNull { matches(it) }
                if (classParameter != null) return RuntimeTypeParameter(metadata, classParameter, classParameters)
            }
        }
        return null
    }
    override val arguments: List<KTypeProjection>
        get() {
            val result = mutableListOf<KTypeProjection>()
            for (argument in type.children(2)) {
                // Proto.number defaults to 0 (IN) for absent fields, but an
                // omitted projection kind means INV in Kotlin metadata.
                val projection = if (argument.has(1)) argument.number(1) else 2
                val nested = metadata.type(argument, 2, 3, typeTableOwner)
                result.add(when (projection) {
                    0 -> KTypeProjection.contravariant(RuntimeType(metadata, nested, parameters, typeTableOwner))
                    1 -> KTypeProjection.covariant(RuntimeType(metadata, nested, parameters, typeTableOwner))
                    3 -> KTypeProjection.STAR
                    else -> KTypeProjection.invariant(RuntimeType(metadata, nested, parameters, typeTableOwner))
                })
            }
            return result
        }
    override fun equals(other: Any?): Boolean =
        (other is RuntimeType || other is RuntimeClassType) && runtimeTypeEquals(this, other as KType)
    override fun hashCode(): Int = runtimeTypeHash(this)
    override fun toString(): String = renderRuntimeType(metadata, type, parameters, typeTableOwner)
}
internal class RuntimeTypeParameter(
    private val metadata: RuntimeMetadata,
    private val node: Proto,
    private val parameters: List<Proto>,
    private val typeTableOwner: Proto? = null
): KTypeParameter {
    constructor(metadata: RuntimeMetadata, node: Proto) : this(metadata, node, emptyList(), null)
    override val name: String get() = metadata.string(node.number(2))
    override val isReified: Boolean get() = node.number(3) != 0
    override val variance: KVariance get() = when (node.number(4, 2)) {
        0 -> KVariance.IN
        1 -> KVariance.OUT
        else -> KVariance.INVARIANT
    }
    override val upperBounds: List<KType> get() {
        val result = mutableListOf<KType>()
        for (bound in node.children(5)) result.add(RuntimeType(metadata, bound, parameters, typeTableOwner))
        for (id in node.packed(6)) {
            result.add(RuntimeType(metadata, metadata.indexedTypeFor(typeTableOwner, id), parameters, typeTableOwner))
        }
        // Kotlin metadata omits the implicit nullable Any upper bound.
        if (result.isEmpty()) {
            result.add(RuntimeClassType(__jvmLoadClass("java.lang.Object", false, null), true))
        }
        return result
    }
    override fun equals(other: Any?): Boolean =
        other is RuntimeTypeParameter && metadata.owner == other.metadata.owner && node.number(1) == other.node.number(1)
    override fun hashCode(): Int = runtimeTypeHash(__jvmClassName(metadata.owner) + "#" + name)
    override fun toString(): String = name
}
private fun runtimeTypeHash(value: String): Int {
    var hash = 0
    for (character in value) hash = hash * 31 + character.code
    return hash
}
private fun runtimeTypeEquals(left: KType, right: KType): Boolean =
    left.classifier == right.classifier && left.arguments == right.arguments && left.isMarkedNullable == right.isMarkedNullable
private fun runtimeTypeHash(type: KType): Int =
    ((type.classifier?.hashCode() ?: 0) * 31 + type.arguments.hashCode()) * 31 + type.isMarkedNullable.hashCode()
internal class RuntimeClassType(
    private val owner: Any,
    private val metadata: RuntimeMetadata? = null,
    override val isMarkedNullable: Boolean = false,
    private val explicitArguments: List<KTypeProjection>? = null
): KType {
    constructor(owner: Any, isMarkedNullable: Boolean, arguments: List<KTypeProjection> = emptyList()) :
        this(owner, null, isMarkedNullable, arguments)
    override val annotations: List<Annotation> get() = emptyList()
    override val arguments: List<KTypeProjection> get() {
        explicitArguments?.let { return it }
        val meta = metadata ?: return emptyList()
        val result = mutableListOf<KTypeProjection>()
        if (!meta.isClass && meta.strings.isEmpty()) {
            for (parameter in (owner as java.lang.Class<*>).getTypeParameters()) {
                result.add(KTypeProjection.invariant(javaRuntimeType(parameter)))
            }
            return result
        }
        for (parameter in meta.root.children(5)) {
            result.add(KTypeProjection.invariant(RuntimeType(meta, Proto(listOf(56, parameter.number(1))), meta.root.children(5))))
        }
        return result
    }

    override val classifier: KClassifier get() = ClassReference(owner as java.lang.Class<Any>)
    override fun equals(other: Any?): Boolean =
        (other is RuntimeClassType || other is RuntimeType) && runtimeTypeEquals(this, other as KType)
    override fun hashCode(): Int = runtimeTypeHash(this)
    override fun toString(): String {
        val name = ClassReference(owner as java.lang.Class<Any>).qualifiedName ?: __jvmClassName(owner)
        val projections = if (arguments.isEmpty()) "" else arguments.joinToString(", ", "<", ">") { projection ->
            when (projection.variance) {
                null -> "*"
                KVariance.IN -> "in " + projection.type
                KVariance.OUT -> "out " + projection.type
                KVariance.INVARIANT -> projection.type.toString()
            }
        }
        return name + projections + if (isMarkedNullable) "?" else ""
    }
}
internal fun javaRuntimeType(type: Any): KType = javaRuntimeType(type, false)
private fun javaRuntimeType(type: Any, platform: Boolean): KType {
    val resolved = resolveJavaRuntimeType(type, platform)
    if (!platform || type is java.lang.Class<*> && __jvmClassIsPrimitive(type)) return resolved
    return RuntimePlatformType(resolved)
}
private fun resolveJavaRuntimeType(type: Any, platform: Boolean): KType {
    if (type is java.lang.reflect.ParameterizedType) {
        val rawType = type.getRawType() as java.lang.Class<Any>
        val arguments = type.getActualTypeArguments().map { javaRuntimeProjection(it, platform) }
        return RuntimeClassType(rawType, false, arguments)
    }
    if (type is java.lang.reflect.TypeVariable<*>) return RuntimeJavaType(type)
    if (type is java.lang.reflect.GenericArrayType) {
        val component = type.getGenericComponentType()
        val array = __jvmLoadClass("[Ljava.lang.Object;", false, null)
        return RuntimeClassType(array, false, listOf(KTypeProjection.invariant(javaRuntimeType(component, platform))))
    }
    if (type !is java.lang.Class<*>) {
        return RuntimeClassType(__jvmLoadClass("java.lang.Object", false, null))
    }
    if (__jvmClassName(type) == "void") return RuntimeClassType(Unit::class.java)
    if (!(type as java.lang.Class<*>).isArray()) return RuntimeClassType(type)
    val component = (type as java.lang.Class<*>).getComponentType()!!
    if (__jvmClassIsPrimitive(component)) return RuntimeClassType(type)
    return RuntimeClassType(type, false, listOf(KTypeProjection.invariant(javaRuntimeType(component, platform))))
}
private fun javaRuntimeProjection(type: Any, platform: Boolean): KTypeProjection {
    if (type is java.lang.reflect.WildcardType) {
        val lower = type.getLowerBounds()
        if (lower.isNotEmpty()) return KTypeProjection.contravariant(javaRuntimeType(lower[0], platform))
        val upper = type.getUpperBounds()
        if (upper.isEmpty() || upper.size == 1 && upper[0] == Any::class.java) return KTypeProjection.STAR
        return KTypeProjection.covariant(javaRuntimeType(upper[0], platform))
    }
    return KTypeProjection.invariant(javaRuntimeType(type, platform))
}
private class RuntimePlatformType(private val resolved: KType): KType {
    override val annotations: List<Annotation> get() = resolved.annotations
    override val classifier: KClassifier? get() = resolved.classifier
    override val arguments: List<KTypeProjection> get() = resolved.arguments
    override val isMarkedNullable: Boolean get() = false
    override fun equals(other: Any?): Boolean = other is RuntimePlatformType && resolved == other.resolved
    override fun hashCode(): Int = resolved.hashCode()
    override fun toString(): String {
        val name = (classifier as? KClass<*>)?.qualifiedName ?: return resolved.toString() + "!"
        if (name == "kotlin.Array") return "kotlin.Array<(out) " + arguments[0].type + ">!"
        if (name.startsWith("kotlin.collections.")) {
            val mutable = if (arguments.lastOrNull()?.variance == KVariance.IN) "Mutable" else "(Mutable)"
            return "kotlin.collections." + mutable + resolved.toString().substringAfter("kotlin.collections.") + "!"
        }
        return resolved.toString() + "!"
    }
}
private class RuntimeJavaType(private val type: Any): KType {
    override val annotations: List<Annotation> get() = emptyList()
    override val classifier: KClassifier get() = RuntimeJavaTypeParameter(type)
    override val arguments: List<KTypeProjection> get() = emptyList()
    override val isMarkedNullable: Boolean get() = false
    override fun equals(other: Any?): Boolean =
        other is RuntimeJavaType && classifier == other.classifier && isMarkedNullable == other.isMarkedNullable
    override fun hashCode(): Int = runtimeTypeHash(toString())
    override fun toString(): String = classifier.toString()
}
private class RuntimeJavaTypeParameter(private val type: Any): KTypeParameter {
    private val variable: java.lang.reflect.TypeVariable<*> get() = type as java.lang.reflect.TypeVariable<*>
    override val variance: KVariance get() = KVariance.INVARIANT
    override val name: String get() = variable.getName()
    override val isReified: Boolean get() = false
    override val upperBounds: List<KType> get() = variable.getBounds().map { javaRuntimeType(it) }
    override fun equals(other: Any?): Boolean = other is RuntimeJavaTypeParameter && type == other.type
    override fun hashCode(): Int = runtimeTypeHash(name)
    override fun toString(): String = name
}

// ValueParameter.vararg_element_type / vararg_element_type_id. Presence matters:
// a valid type-table index may be zero, and an ordinary array is not a vararg.
private fun Proto.declaresVararg(): Boolean = has(4) || has(6)

// Function.receiver_type / receiver_type_id use the same presence contract.
private fun Proto.hasExtensionReceiver(): Boolean = has(5) || has(8)

internal class RuntimeParameter(
    private val key: RuntimeCallable,
    override val index: Int,
    override val name: String?,
    override val isOptional: Boolean,
    override val isVararg: Boolean,
    override val annotations: List<Annotation>,
    override val kind: KParameter.Kind,
    override val type: KType
): KParameter {
    override fun equals(other: Any?): Boolean = other is RuntimeParameter && key == other.key && index == other.index
    override fun hashCode(): Int = key.hashCode() * 31 + index
}
internal fun adaptArgument(value: Any?, target: Any): Any? {
    if (value == null || (target as java.lang.Class<*>).isInstance(value)) return value
    for (method in (__jvmClassOf(value) as java.lang.Class<*>).getDeclaredMethods()) {
        if ((method as java.lang.reflect.Method).getName() == "unbox-impl") return __jvmMethodInvoke(method, value, arrayOf<Any?>())
    }
    return value
}
internal fun invokeMethod(method: Any, receiver: Any?, args: Array<Any?>): Any? {
    try { return __jvmMethodInvoke(method, receiver, args) }
    catch (failure: Throwable) {
        if (__jvmClassName(__jvmClassOf(failure)) == "java.lang.reflect.InvocationTargetException") throw __jvmInvocationCause(failure)!!
        throw failure
    }
}
internal fun boxResult(value: Any?, metadata: RuntimeMetadata, type: Proto): Any? {
    if (value === kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED) return value
    if (!type.has(6)) return value
    val name = metadata.string(type.number(6))
    if (name == "kotlin/Unit" && type.number(3) == 0) return Unit
    val klass = loadMetadataType(name, metadata.owner)
    if ((RuntimeMetadata(klass).root.number(1) and 8192) == 0 || value == null && type.number(3) != 0) return value
    if (value != null && (klass as java.lang.Class<*>).isInstance(value)) return value
    for (method in (klass as java.lang.Class<*>).getDeclaredMethods()) if ((method as java.lang.reflect.Method).getName() == "box-impl") return invokeMethod(method, null, arrayOf(value))
    return value
}
internal fun kotlinVisibility(flags: Int): KVisibility? = when ((flags and 14) ushr 1) {
    0 -> KVisibility.INTERNAL
    1, 4 -> KVisibility.PRIVATE
    2 -> KVisibility.PROTECTED
    3 -> KVisibility.PUBLIC
    else -> null
}

internal fun javaVisibility(modifiers: Int): KVisibility? = when {
    (modifiers and 1) != 0 -> KVisibility.PUBLIC
    (modifiers and 2) != 0 -> KVisibility.PRIVATE
    (modifiers and 4) != 0 -> KVisibility.PROTECTED
    else -> null
}

internal class RuntimeCallableModifiers(
    val visibility: KVisibility?, val isFinal: Boolean, val isOpen: Boolean, val isAbstract: Boolean
)

internal fun kotlinCallableModifiers(flags: Int, constructor: Boolean): RuntimeCallableModifiers {
    val modality = if (constructor) 0 else flags and 48
    return RuntimeCallableModifiers(kotlinVisibility(flags), modality == 0, modality == 16, modality == 32)
}

internal fun javaCallableModifiers(modifiers: Int, constructor: Boolean): RuntimeCallableModifiers {
    val isAbstract = (modifiers and 1024) != 0
    val isFinal = constructor || (modifiers and 16) != 0
    val visibility = if ((modifiers and 4) != 0) null else javaVisibility(modifiers)
    return RuntimeCallableModifiers(visibility, isFinal, !isFinal && !isAbstract, isAbstract)
}

open class RuntimeCallable(
    protected open val ownerClass: Any,
    private val displayName: String,
    protected open val signatureString: String,
    protected val boundReceiver: Any?,
    protected val bound: Boolean
): KCallable<Any?> {
    @kotlin.jvm.JvmField protected val receiver: Any? = boundReceiver
    protected val metadata: RuntimeMetadata get() = RuntimeMetadata(ownerClass)
    protected val node: Proto get() = metadata.callable(signatureString)
    protected val constructor: Boolean get() = signatureString.startsWith("<init>(")
    protected val method: Any get() {
        if (constructor) {
            for (constructor in __jvmDeclaredConstructors(ownerClass)) {
                if ("<init>" + executableDescriptor(constructor, true) == signatureString) { __jvmSetAccessible(constructor, true); return constructor }
            }
            throw IllegalStateException("Missing reflected JVM constructor: $signatureString")
        }
        return findMethod(ownerClass, signatureString)
    }
    private val isAnnotationConstructor: Boolean get() = (ownerClass as java.lang.Class<*>).isAnnotation() && displayName == "<init>"
    private fun takesInstance(method: Any): Boolean = !constructor && ((method as java.lang.reflect.Executable).getModifiers() and 8) == 0
    private fun annotationsAt(annotations: Array<Array<Annotation>>, index: Int): List<Annotation> =
        if (index < annotations.size) expandAnnotations(annotations[index]) else emptyList()

    internal open fun callableModifiers(): RuntimeCallableModifiers {
        var declaring: Any? = ownerClass
        while (declaring != null) {
            val current = declaring!! as java.lang.Class<*>
            val declaration = RuntimeMetadata(current).callableOrNull(signatureString)
            if (declaration != null) {
                val flags = if (constructor) declaration.number(1, 6)
                    else declaration.number(9, declaration.number(1, 6))
                return kotlinCallableModifiers(flags, constructor)
            }
            val physical = if (constructor) method else declaredMethodOrNull(current, signatureString)
            if (physical != null) {
                return javaCallableModifiers((physical as java.lang.reflect.Executable).getModifiers(), constructor)
            }
            declaring = current.getSuperclass()
        }
        throw IllegalStateException("Missing reflected callable: $signatureString")
    }

    override val visibility: KVisibility? get() = callableModifiers().visibility
    override val isFinal: Boolean get() = callableModifiers().isFinal
    override val isOpen: Boolean get() = callableModifiers().isOpen
    override val isAbstract: Boolean get() = callableModifiers().isAbstract
    override val name: String get() = displayName
    override val isSuspend: Boolean get() = (node.number(9) and 8192) != 0
    override val returnType: KType get() {
        if (displayName == "<init>") return RuntimeClassType(ownerClass, metadata)
        if (metadata.strings.isEmpty()) return javaRuntimeType((method as java.lang.reflect.Method).getReturnType())
        return RuntimeType(metadata, metadata.type(node, 3, 7), node.children(4), node)
    }
    override val typeParameters: List<KTypeParameter> get() {
        val result = mutableListOf<KTypeParameter>()
        val parameters = node.children(4)
        for (parameter in parameters) result.add(RuntimeTypeParameter(metadata, parameter, parameters, node))
        return result
    }
    override val annotations: List<Annotation> get() = if (isAnnotationConstructor) emptyList() else visibleAnnotations(method)
    @OptIn(ExperimentalContextParameters::class)
    override val parameters: List<KParameter> get() {
        val result = mutableListOf<KParameter>()
        val metadata = metadata
        val node = metadata.callable(signatureString)
        val typeParameters = if (displayName == "<init>") emptyList() else node.children(4)
        fun valueType(parameter: Proto): KType = RuntimeType(metadata, metadata.type(parameter, 3, 5, node), typeParameters, node)
        if (isAnnotationConstructor) {
            for (parameter in node.children(2)) {
                val name = metadata.string(parameter.number(2))
                var optional = false
                for (method in (ownerClass as java.lang.Class<*>).getDeclaredMethods()) if ((method as java.lang.reflect.Method).getName() == name) optional = (method as java.lang.reflect.Method).getDefaultValue() != null
                result.add(RuntimeParameter(this, result.size, name, optional, parameter.declaresVararg(), emptyList(), KParameter.Kind.VALUE, valueType(parameter)))
            }
            return result
        }
        val method = method
        val instance = takesInstance(method)
        if (instance && !bound) result.add(RuntimeParameter(this, 0, null, false, false, emptyList(), KParameter.Kind.INSTANCE, RuntimeClassType(ownerClass, metadata)))
        val declarations = node.children(if (displayName == "<init>") 2 else 6)
        val annotations = (method as java.lang.reflect.Executable).getParameterAnnotations()
        if (node.bytes.isEmpty()) {
            val parameters = (method as java.lang.reflect.Executable).getParameters()
            val hasJavaVararg = ((method as java.lang.reflect.Executable).getModifiers() and 0x0080) != 0
            var parameterIndex = 0
            while (parameterIndex < parameters.size) {
                val isVararg = hasJavaVararg && parameterIndex == parameters.size - 1
                result.add(RuntimeParameter(this, result.size, null, false, isVararg, annotationsAt(annotations, parameterIndex),
                    KParameter.Kind.VALUE, javaRuntimeType(parameters[parameterIndex].getParameterizedType(), true)))
                parameterIndex++
            }
            return result
        }
        // Function.context_parameter (13) precedes the extension receiver
        // in the JVM descriptor and in the ordinary reflective parameter list.
        val contextParameters = if (displayName == "<init>") emptyList() else node.children(13)
        var contextIndex = 0
        for (parameter in contextParameters) {
            result.add(RuntimeParameter(this, result.size, metadata.string(parameter.number(2)), false, false, annotationsAt(annotations, contextIndex), KParameter.Kind.CONTEXT, valueType(parameter)))
            contextIndex++
        }
        val receiverOffset = if (node.hasExtensionReceiver()) 1 else 0
        if (receiverOffset == 1 && !bound) {
            val type = RuntimeType(metadata, metadata.type(node, 5, 8), typeParameters, node)
            result.add(RuntimeParameter(this, result.size, null, false, false, annotationsAt(annotations, contextParameters.size), KParameter.Kind.EXTENSION_RECEIVER, type))
        }
        var index = 0
        while (index < declarations.size) {
            val parameter = declarations[index]
            val javaIndex = index + contextParameters.size + receiverOffset
            result.add(RuntimeParameter(this, result.size, metadata.string(parameter.number(2)), (parameter.number(1) and 2) != 0, parameter.declaresVararg(), annotationsAt(annotations, javaIndex),
                KParameter.Kind.VALUE, valueType(parameter)))
            index++
        }
        return result
    }
    protected open fun resultType(): Proto {
        if (displayName != "<init>") return metadata.type(node, 3, 7)
        return Proto(emptyList())
    }
    override fun call(vararg args: Any?): Any? = callArray(args)
    open fun callArray(args: Array<out Any?>, unwrapException: Boolean = false): Any? {
        if (isAnnotationConstructor) {
            val values = mutableMapOf<String, Any?>()
            val parameters = parameters
            if (args.size != parameters.size) throw IllegalArgumentException("Wrong annotation constructor arity")
            for (parameter in parameters) values[parameter.name!!] = args[parameter.index]
            return constructAnnotation(ownerClass, values)
        }
        val method = method
        val instance = takesInstance(method)
        val parameterTypes = (method as java.lang.reflect.Executable).getParameterTypes()
        val receiverCount = if (instance && !bound) 1 else 0
        val boundCount = if (bound && !instance && !constructor) 1 else 0
        val arity = parameterTypes.size + receiverCount - boundCount
        if (args.size != arity) throw IllegalArgumentException("Callable expects $arity arguments, but ${args.size} were provided.")
        var offset = 0
        val receiver = if (instance) { if (bound) boundReceiver else args[offset++] } else null
        val actual = arrayOfNulls<Any?>(parameterTypes.size)
        var index = 0
        if (bound && !instance && !constructor) { actual[0] = adaptArgument(boundReceiver, parameterTypes[0]); index = 1 }
        while (index < parameterTypes.size) { actual[index] = adaptArgument(args[offset++], parameterTypes[index]); index++ }
        val value: Any? = if (constructor) __jvmConstructorInvoke(method, actual) else if (unwrapException) invokeMethod(method, receiver, actual) else __jvmMethodInvoke(method, receiver, actual)
        if (displayName == "<init>" && !constructor) {
            for (box in (ownerClass as java.lang.Class<*>).getDeclaredMethods()) if ((box as java.lang.reflect.Method).getName() == "box-impl") return invokeMethod(box, null, arrayOf(value))
        }
        return if (constructor) value else boxResult(value, metadata, resultType())
    }
    fun reflectedElement(): Any = method
    fun callSuspending(args: Array<out Any?>, completion: kotlin.coroutines.Continuation<Any?>): Any? {
        if (!isSuspend) return callArray(args)
        val metadata = metadata
        val returnNode = resultType()
        val forwarding = object: kotlin.coroutines.Continuation<Any?> {
            override val context: kotlin.coroutines.CoroutineContext get() = completion.context
            override fun resumeWith(result: kotlin.Result<Any?>) {
                val raw = __jvmResultValue(result)
                val value = if (raw is kotlin.Result.Failure) raw else boxResult(raw, metadata, returnNode)
                __jvmResume(completion, value)
            }
        }
        val actual = arrayOfNulls<Any?>(args.size + 1)
        var index = 0
        while (index < args.size) { actual[index] = args[index]; index++ }
        actual[index] = forwarding
        return callArray(actual)
    }
    override fun callBy(args: Map<KParameter, Any?>): Any? {
        if (isAnnotationConstructor) {
            val values = mutableMapOf<String, Any?>()
            for (parameter in parameters) if (args.containsKey(parameter)) values[parameter.name!!] = args[parameter]
            return constructAnnotation(ownerClass, values)
        }
        val parameters = parameters
        val values = arrayOfNulls<Any?>(parameters.size)
        var missing = false
        for (parameter in parameters) {
            if (args.containsKey(parameter)) values[parameter.index] = args[parameter]
            else if (parameter.isOptional) missing = true
            else throw IllegalArgumentException("Missing required argument: ${parameter.name}")
        }
        if (!missing) return callArray(values)
        return callDefault(args, parameters, values)
    }
    private fun callDefault(args: Map<KParameter, Any?>, parameters: List<KParameter>, values: Array<Any?>): Any? {
        val method = method
        val originalTypes = (method as java.lang.reflect.Executable).getParameterTypes()
        val instance = takesInstance(method)
        val receiverOffset = if (instance && !bound) 1 else 0
        val extensionOffset = if (node.hasExtensionReceiver()) 1 else 0
        val contextOffset = if (displayName == "<init>") 0 else node.children(13).size
        val valueParameters = node.children(if (displayName == "<init>") 2 else 6)
        // Kotlin's default-argument mask reserves a bit for every context
        // parameter before the value parameters, but not for either receiver.
        val maskCount = (contextOffset + valueParameters.size + 31) / 32
        val actual = arrayOfNulls<Any?>(originalTypes.size + (if (instance) 1 else 0) + maskCount + 1)
        var index = 0
        if (instance) actual[index++] = if (bound) boundReceiver else values[0]
        if (bound && !instance && !constructor) actual[index++] = boundReceiver
        var input = receiverOffset
        while (input < values.size) {
            val target = originalTypes[index - (if (instance) 1 else 0)]
            val parameter = parameters[input]
            actual[index++] = if (args.containsKey(parameter)) adaptArgument(values[input], target) else defaultValue(target)
            input++
        }
        var maskIndex = 0
        while (maskIndex < maskCount) {
            var mask = 0
            var bit = 0
            while (bit < 32) {
                val maskParameter = maskIndex * 32 + bit
                if (maskParameter >= contextOffset) {
                    val parameterIndex = receiverOffset + (if (bound) 0 else extensionOffset) + maskParameter
                    if (parameterIndex < parameters.size && !args.containsKey(parameters[parameterIndex])) mask = mask or (1 shl bit)
                }
                bit++
            }
            actual[index++] = mask
            maskIndex++
        }
        // Arity alone cannot distinguish overloaded default dispatchers.
        val originalDescriptor = executableDescriptor(method, constructor)
        var expectedDescriptor = "("
        if (instance) expectedDescriptor += classDescriptor(ownerClass)
        expectedDescriptor += originalDescriptor.substringAfter("(").substringBefore(")")
        var mask = 0
        while (mask < maskCount) { expectedDescriptor += "I"; mask++ }
        expectedDescriptor += if (constructor) "Lkotlin/jvm/internal/DefaultConstructorMarker;)V" else "Ljava/lang/Object;)" + originalDescriptor.substringAfter(")")
        if (constructor) {
            for (candidate in __jvmDeclaredConstructors(ownerClass)) {
                if (executableDescriptor(candidate, true) == expectedDescriptor) {
                    __jvmSetAccessible(candidate, true)
                    return __jvmConstructorInvoke(candidate, actual)
                }
            }
        } else {
            val name = signatureString.substringBefore("(") + "$" + "default"
            for (candidate in (ownerClass as java.lang.Class<*>).getDeclaredMethods()) {
                if ((candidate as java.lang.reflect.Method).getName() == name && executableDescriptor(candidate) == expectedDescriptor) {
                    __jvmSetAccessible(candidate, true)
                    return boxResult(__jvmMethodInvoke(candidate, null, actual), metadata, resultType())
                }
            }
        }
        throw IllegalStateException("Missing default argument dispatcher")
    }
    override fun equals(other: Any?): Boolean = other is RuntimeCallable && ownerClass == other.ownerClass && signatureString == other.signatureString && bound == other.bound && boundReceiver == other.boundReceiver
    override fun hashCode(): Int = ownerClass.hashCode() * 31 + signatureString.hashCode()
    override fun toString(): String {
        if (constructor) return "fun <init>"
        val typeParameters = node.children(4)
        var result = if (isSuspend) "suspend fun " else "fun "
        if (!typeParameters.isEmpty()) {
            result += "<"
            var index = 0
            while (index < typeParameters.size) {
                if (index != 0) result += ", "
                result += metadata.string(typeParameters[index].number(2))
                index++
            }
            result += "> "
        }
        if (node.hasExtensionReceiver()) result += renderRuntimeType(metadata, metadata.type(node, 5, 8), typeParameters) + "."
        else if (metadata.isClass) result += (ClassReference(ownerClass as java.lang.Class<Any>).qualifiedName ?: displayName) + "."
        result += displayName + "("
        val declarations = node.children(6)
        var index = 0
        while (index < declarations.size) {
            if (index != 0) result += ", "
            result += renderRuntimeType(metadata, metadata.type(declarations[index], 3, 5), typeParameters)
            index++
        }
        return result + "): " + renderRuntimeType(metadata, resultType(), typeParameters)
    }
}
internal fun defaultValue(type: Any): Any? = when (__jvmClassName(type)) {
    "boolean" -> false
    "byte" -> 0.toByte()
    "short" -> 0.toShort()
    "char" -> 0.toChar()
    "int" -> 0
    "long" -> 0L
    "float" -> 0.0f
    "double" -> 0.0
    else -> null
}

open class RuntimeFunction(owner: Any, name: String, signature: String, receiver: Any?, bound: Boolean): RuntimeCallable(owner, name, signature, receiver, bound), KFunction<Any?> {
    override val isInline: Boolean get() = (node.number(9) and 1024) != 0
    override val isOperator: Boolean get() = (node.number(9) and 256) != 0
    override val isInfix: Boolean get() = (node.number(9) and 512) != 0
    override val isExternal: Boolean get() = (node.number(9) and 4096) != 0
}
