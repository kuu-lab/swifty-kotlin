@file:kotlin.jvm.JvmName("JvmClassMappingKt")
package kotlin.jvm
import kotlin.jvm.internal.ClassReference
fun <T : Any> getJavaClass(type: kotlin.reflect.KClass<T>): java.lang.Class<T> = (type as ClassReference<T>).jClass
fun <T : Any> getKotlinClass(type: java.lang.Class<T>): kotlin.reflect.KClass<T> = ClassReference<T>(type) as kotlin.reflect.KClass<T>

public inline val <T : Any> T.javaClass: java.lang.Class<T>
    @Suppress("UsePropertyAccessSyntax")
    get() = (this as java.lang.Object).getClass() as java.lang.Class<T>
