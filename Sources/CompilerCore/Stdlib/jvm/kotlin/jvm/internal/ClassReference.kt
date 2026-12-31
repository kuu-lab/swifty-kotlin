package kotlin.jvm.internal
import kotlin.reflect.*
import kotlin.reflect.jvm.internal.*

class ClassReference<T : Any>(val jClass: java.lang.Class<T>): KClass<T> {
    private val metadata: RuntimeMetadata get() = RuntimeMetadata(jClass)
    private val flags: Int get() = metadata.root.number(1)
    override val simpleName: String? get() {
        if (__jvmClassIsAnonymous(jClass)) return null
        val name = __jvmClassName(jClass)
        val mapped = kotlinName(name)
        return if (mapped == null) __jvmClassSimpleName(jClass) else mapped.substringAfterLast(".")
    }
    override val qualifiedName: String? get() {
        if (__jvmClassIsAnonymous(jClass) || __jvmClassIsLocal(jClass)) return null
        val name = __jvmClassName(jClass)
        val simple = kotlinName(name)
        return if (simple != null) "kotlin.$simple" else name.replace("$", ".")
    }
    override val visibility: KVisibility? get() {
        if (__jvmClassIsLocal(jClass) || __jvmClassIsAnonymous(jClass)) return null
        val info = metadata
        if (info.isClass) return kotlinVisibility(info.root.number(1, 6))
        return javaVisibility(__jvmClassModifiers(jClass))
    }
    override val annotations: List<Annotation> get() = visibleAnnotations(jClass)
    override val members: Collection<KCallable<*>> get() {
        val result = mutableListOf<KCallable<*>>()
        collectMembers(jClass, false, result, mutableSetOf<String>(), mutableSetOf<Any>())
        return result
    }
    override val constructors: Collection<KFunction<T>> get() {
        val result = mutableListOf<KFunction<T>>()
        for (node in metadata.constructors()) result.add(RuntimeFunction(jClass, "<init>", metadata.signature(node, true), null, false) as KFunction<T>)
        return result
    }
    override val sealedSubclasses: List<KClass<out T>> get() {
        val info = metadata
        if (!info.isClass || (info.root.number(1) and 48) != 48) return emptyList()
        val children = mutableListOf<KClass<out T>>()
        // Kotlin class metadata records direct sealed children as qualified names.
        for (index in info.root.packed(16)) {
            val name = info.string(index)
            if (name.isEmpty()) continue
            try {
                val child = loadMetadataType(name, jClass)
                children.add(ClassReference(child as java.lang.Class<T>))
            } catch (missing: java.lang.ClassNotFoundException) {
                // A missing optional subclass is not a loaded KClass.
            }
        }
        return children
    }
    override val nestedClasses: Collection<KClass<*>> get() {
        val result = mutableListOf<KClass<*>>()
        for (nested in jClass.getDeclaredClasses()) result.add(ClassReference(nested as java.lang.Class<Any>))
        return result
    }
    private val declaredParameters: Lazy<List<KTypeParameter>> = lazy { readTypeParameters() }
    override val typeParameters: List<KTypeParameter> get() = declaredParameters.value
    private fun readTypeParameters(): List<KTypeParameter> {
        val info = metadata
        val result = mutableListOf<KTypeParameter>()
        if (info.isClass) {
            if (!info.root.has(3)) throw UnsupportedOperationException("Missing class metadata for " + __jvmClassName(jClass))
            val parameters = info.root.children(5)
            for (parameter in parameters) result.add(RuntimeTypeParameter(info, parameter, parameters))
        } else if (jClass.isArray()) {
            if (!__jvmClassIsPrimitive(jClass.getComponentType()!!)) result.add(ArrayTypeParameter(jClass))
        } else {
            for (parameter in jClass.getTypeParameters()) {
                result.add(javaRuntimeType(parameter).classifier as KTypeParameter)
            }
        }
        return result
    }
    override val supertypes: List<KType> get() {
        if (metadata.isClass) {
            val parameters = metadata.root.children(5)
            val result = mutableListOf<KType>()
            for (supertype in metadata.root.children(6)) {
                result.add(RuntimeType(metadata, supertype, parameters))
            }
            for (supertypeID in metadata.root.packed(2)) {
                val type = metadata.indexedType(supertypeID)
                result.add(RuntimeType(metadata, type, parameters))
            }
            val superclass = (jClass as java.lang.Class<*>).getSuperclass()
            if (superclass == null || __jvmClassName(superclass) == "java.lang.Object") {
                var hasAny = false
                for (supertype in result) {
                    if (reflectionTypeClassifierName(supertype) == "kotlin.Any") {
                        hasAny = true
                        break
                    }
                }
                if (!hasAny) result.add(javaRuntimeType(__jvmLoadClass("java.lang.Object", false, null)))
            }
            return result
        }
        val result = mutableListOf<KType>()
        val isPrimitive = __jvmClassIsPrimitive(jClass)
        val primitiveName = if (isPrimitive) __jvmClassName(jClass) else ""
        val reflectionClass = normalizedClass(jClass)
        val superclass = (reflectionClass as java.lang.Class<*>).getGenericSuperclass()
        if (superclass != null) result.add(javaRuntimeType(superclass))
        for (interfaceType in (reflectionClass as java.lang.Class<*>).getGenericInterfaces()) {
            val supertype = javaRuntimeType(interfaceType)
            val classifierName = reflectionTypeClassifierName(supertype)
            if (isPrimitive && (classifierName == "java.lang.constant.Constable" || classifierName == "java.lang.constant.ConstantDesc")) continue
            result.add(supertype)
        }
        if (isPrimitive && (primitiveName == "byte" || primitiveName == "short" || primitiveName == "char"
                || primitiveName == "int" || primitiveName == "long" || primitiveName == "float"
                || primitiveName == "double" || primitiveName == "boolean")) {
            var hasSerializable = false
            for (supertype in result) {
                if (reflectionTypeClassifierName(supertype) == "java.io.Serializable") {
                    hasSerializable = true
                    break
                }
            }
            if (!hasSerializable) result.add(javaRuntimeType(__jvmLoadClass("java.io.Serializable", false, null)))
        }
        if ((reflectionClass as java.lang.Class<*>).isInterface() && result.none { it.classifier == ClassReference(__jvmLoadClass("java.lang.Object", false, null) as java.lang.Class<Any>) }) {
            result.add(javaRuntimeType(__jvmLoadClass("java.lang.Object", false, null)))
        }
        if (isPrimitive && (primitiveName == "char" || primitiveName == "boolean")) {
            var anyIndex = -1
            for (index in result.indices) {
                if (reflectionTypeClassifierName(result[index]) == "kotlin.Any") {
                    anyIndex = index
                    break
                }
            }
            if (anyIndex >= 0 && anyIndex < result.lastIndex) result.add(result.removeAt(anyIndex))
        }
        return result
    }
    override val objectInstance: T? get() {
        if ((flags and 448) != 320 && !isCompanion) return null
        for (memberField in jClass.getDeclaredFields()) if ((memberField as java.lang.reflect.Field).getName() == "INSTANCE") return (memberField as java.lang.reflect.Field).get(null) as T?
        if (isCompanion) {
            val outerName = __jvmClassName(jClass).substringBeforeLast("$")
            val outer = __jvmLoadClass(outerName, false, jClass.getClassLoader())
            for (memberField in (outer as java.lang.Class<*>).getDeclaredFields()) if ((memberField as java.lang.reflect.Field).getName() == __jvmClassSimpleName(jClass)) return (memberField as java.lang.reflect.Field).get(null) as T?
        }
        return null
    }
    override val isFinal: Boolean get() = if (metadata.root.bytes.isEmpty()) (__jvmClassModifiers(jClass) and 16) != 0 else (flags and 48) == 0
    override val isOpen: Boolean get() = (flags and 48) == 16
    override val isAbstract: Boolean get() = if (metadata.root.bytes.isEmpty()) (__jvmClassModifiers(jClass) and 1024) != 0 else (flags and 48) == 32
    override val isSealed: Boolean get() = (flags and 48) == 48
    override val isData: Boolean get() = (flags and 1024) != 0
    override val isInner: Boolean get() = (flags and 512) != 0
    override val isCompanion: Boolean get() = (flags and 448) == 384
    override val isFun: Boolean get() = (flags and 16384) != 0
    override val isValue: Boolean get() = (flags and 8192) != 0
    override fun isInstance(value: Any?): Boolean {
        if (!__jvmClassIsPrimitive(jClass)) return jClass.isInstance(value)
        return when (__jvmClassName(jClass)) {
            "int" -> value is Int
            "long" -> value is Long
            "byte" -> value is Byte
            "short" -> value is Short
            "char" -> value is Char
            "float" -> value is Float
            "double" -> value is Double
            "boolean" -> value is Boolean
            else -> false
        }
    }
    override fun equals(other: Any?): Boolean = other is ClassReference<*> && normalizedClass(jClass) == normalizedClass(other.jClass)
    override fun hashCode(): Int = normalizedClass(jClass).hashCode()
    override fun toString(): String {
        val name = __jvmClassName(jClass)
        val mapped = kotlinName(name)
        return "class ${if (mapped == null) name else "kotlin.$mapped"}"
    }
}
// Return types can be covariant; JVM bridges identify erased overrides too.
private fun memberKey(signature: String): String = signature.substringBefore(")") + ")"
private fun isInheritedMember(flags: Int): Boolean {
    val visibility = flags and 14
    return visibility != 2 && visibility != 8 && visibility != 10
}
private fun collectMembers(owner: Any, inherited: Boolean, result: MutableList<KCallable<*>>, signatures: MutableSet<String>, visited: MutableSet<Any>) {
    if (!visited.add(owner)) return
    val metadata = RuntimeMetadata(owner)
    for (node in metadata.functions()) {
        val flags = node.number(9, node.number(1))
        val signature = metadata.signature(node)
        if ((!inherited || isInheritedMember(flags)) && signatures.add(memberKey(signature))) {
            result.add(RuntimeFunction(owner, metadata.string(node.number(2)), signature, null, false))
        }
    }
    for (node in metadata.properties()) {
        val flags = node.number(11, node.number(1))
        val signature = metadata.propertySignature(node, 3)
        if ((!inherited || isInheritedMember(flags)) && signatures.add(memberKey(signature))) {
            val hasExtension = metadata.isClass && (node.has(5) || node.has(10)) && node.children(17).isEmpty()
            result.add(propertyReference(owner, metadata.string(node.number(2)), signature, (flags and 256) != 0, hasExtension))
        }
    }
    // Bridges are not separate Kotlin members, but suppress overridden ancestors.
    for (method in (owner as java.lang.Class<*>).getDeclaredMethods()) {
        if (((method as java.lang.reflect.Executable).getModifiers() and 10) == 0) signatures.add(memberKey((method as java.lang.reflect.Method).getName() + executableDescriptor(method)))
    }
    val parent = (owner as java.lang.Class<*>).getSuperclass()
    if (parent != null) collectMembers(parent, true, result, signatures, visited)
    for (parentInterface in (owner as java.lang.Class<*>).getInterfaces()) collectMembers(parentInterface, true, result, signatures, visited)
}

private fun kotlinName(name: String): String? = when (name) {
    "int", "java.lang.Integer" -> "Int"
    "long", "java.lang.Long" -> "Long"
    "byte", "java.lang.Byte" -> "Byte"
    "short", "java.lang.Short" -> "Short"
    "char", "java.lang.Character" -> "Char"
    "float", "java.lang.Float" -> "Float"
    "double", "java.lang.Double" -> "Double"
    "boolean", "java.lang.Boolean" -> "Boolean"
    "java.lang.String" -> "String"
    "java.lang.Object" -> "Any"
    "java.lang.Throwable" -> "Throwable"
    "java.lang.Number" -> "Number"
    "java.lang.CharSequence" -> "CharSequence"
    "java.lang.Comparable" -> "Comparable"
    "java.lang.Enum" -> "Enum"
    "java.lang.annotation.Annotation" -> "Annotation"
    "java.lang.Cloneable" -> "Cloneable"
    "java.lang.Iterable" -> "collections.Iterable"
    "java.util.Iterator" -> "collections.Iterator"
    "java.util.ListIterator" -> "collections.ListIterator"
    "java.util.Collection" -> "collections.Collection"
    "java.util.List" -> "collections.List"
    "java.util.Set" -> "collections.Set"
    "java.util.Map" -> "collections.Map"
    "java.util.Map\$Entry" -> "collections.Map.Entry"
    "[I" -> "IntArray"
    "[J" -> "LongArray"
    "[B" -> "ByteArray"
    "[S" -> "ShortArray"
    "[C" -> "CharArray"
    "[F" -> "FloatArray"
    "[D" -> "DoubleArray"
    "[Z" -> "BooleanArray"
    else -> if (name.startsWith("[")) "Array" else if (name.startsWith("kotlin.jvm.functions.Function")) name.substringAfterLast(".") else null
}

private class ArrayTypeParameter(private val owner: java.lang.Class<*>): KTypeParameter {
    override val name: String get() = "T"
    override val variance: KVariance get() = KVariance.INVARIANT
    override val isReified: Boolean get() = false
    override val upperBounds: List<KType> get() = listOf(RuntimeClassType(__jvmLoadClass("java.lang.Object", false, null), true))
    override fun equals(other: Any?): Boolean = other is ArrayTypeParameter && owner == other.owner
    override fun hashCode(): Int = owner.hashCode()
    override fun toString(): String = name
}

private fun reflectionTypeClassifierName(type: KType): String? =
    (type.classifier as? KClass<*>)?.qualifiedName

internal fun normalizedClass(type: Any): Any {
    if (!__jvmClassIsPrimitive(type)) return type
    val name = when (__jvmClassName(type)) {
        "int" -> "java.lang.Integer"
        "long" -> "java.lang.Long"
        "byte" -> "java.lang.Byte"
        "short" -> "java.lang.Short"
        "char" -> "java.lang.Character"
        "float" -> "java.lang.Float"
        "double" -> "java.lang.Double"
        "boolean" -> "java.lang.Boolean"
        "void" -> "java.lang.Void"
        else -> __jvmClassName(type)
    }
    return __jvmLoadClass(name, false, null)
}
