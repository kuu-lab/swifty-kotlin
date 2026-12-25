package kotlin.jvm

import java.lang.Class
import kotlin.internal.KsSymbolName
import kotlin.reflect.KClass

@KsSymbolName("__kk_kclass_java_class")
private external fun <T : Any> __javaFromKClass(value: KClass<T>): Class<T>

// Preserve the legacy Native function alongside the standard Kotlin property.
public fun <T : Any> KClass<T>.java(): Class<T> = __javaFromKClass(this)

public val <T : Any> KClass<T>.java: Class<T>
    get() = __javaFromKClass(this)

// Historically supported by Swifty Kotlin as the runtime class of the KClass object.
// Keep this distinct from java, which gives the represented class.
public val <T : Any> KClass<T>.javaClass: Class<KClass<T>>
    get() = this.javaClass()
