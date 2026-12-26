@file:kotlin.jvm.JvmName("JvmClassMappingKt")
package kotlin.jvm
import kotlin.jvm.internal.ClassReference
import kotlin.jvm.internal.__jvmClassIsPrimitive
import kotlin.jvm.internal.__jvmClassName
@get:kotlin.jvm.JvmName("getJavaClass")
public val <T : Any> kotlin.reflect.KClass<T>.java: java.lang.Class<T>
    get() = (this as ClassReference<T>).jClass

/** Returns the Kotlin class of an annotation's actual declaration type. */
public val <T : Annotation> T.annotationClass: kotlin.reflect.KClass<out T>
    get() = (this as java.lang.annotation.Annotation).annotationType().kotlin as kotlin.reflect.KClass<out T>

@get:kotlin.jvm.JvmName("getKotlinClass")
public val <T : Any> java.lang.Class<T>.kotlin: kotlin.reflect.KClass<T>
    get() = ClassReference<T>(this) as kotlin.reflect.KClass<T>

/** Returns the corresponding primitive Java class, if one exists. */
public val <T : Any> kotlin.reflect.KClass<T>.javaPrimitiveType: java.lang.Class<T>?
    get() {
        val type = this.java
        if (__jvmClassIsPrimitive(type)) return type
        return when (__jvmClassName(type)) {
            "java.lang.Boolean" -> Boolean::class.java
            "java.lang.Byte" -> Byte::class.java
            "java.lang.Character" -> Char::class.java
            "java.lang.Short" -> Short::class.java
            "java.lang.Integer" -> Int::class.java
            "java.lang.Long" -> Long::class.java
            "java.lang.Float" -> Float::class.java
            "java.lang.Double" -> Double::class.java
            "java.lang.Void" -> java.lang.Void.TYPE
            else -> null
        } as java.lang.Class<T>?
    }

public inline val <T : Any> T.javaClass: java.lang.Class<T>
    @Suppress("UsePropertyAccessSyntax")
    get() = (this as java.lang.Object).getClass() as java.lang.Class<T>
