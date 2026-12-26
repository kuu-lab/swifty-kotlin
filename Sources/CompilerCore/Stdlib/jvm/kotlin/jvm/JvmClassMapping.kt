@file:kotlin.jvm.JvmName("JvmClassMappingKt")
package kotlin.jvm
import kotlin.jvm.internal.ClassReference
@get:kotlin.jvm.JvmName("getJavaClass")
public val <T : Any> kotlin.reflect.KClass<T>.java: java.lang.Class<T>
    get() = (this as ClassReference<T>).jClass

/** Returns the Kotlin class of an annotation's actual declaration type. */
public val <T : Annotation> T.annotationClass: kotlin.reflect.KClass<out T>
    get() = (this as java.lang.annotation.Annotation).annotationType().kotlin as kotlin.reflect.KClass<out T>

@get:kotlin.jvm.JvmName("getKotlinClass")
public val <T : Any> java.lang.Class<T>.kotlin: kotlin.reflect.KClass<T>
    get() = ClassReference<T>(this) as kotlin.reflect.KClass<T>

public inline val <T : Any> T.javaClass: java.lang.Class<T>
    @Suppress("UsePropertyAccessSyntax")
    get() = (this as java.lang.Object).getClass() as java.lang.Class<T>
