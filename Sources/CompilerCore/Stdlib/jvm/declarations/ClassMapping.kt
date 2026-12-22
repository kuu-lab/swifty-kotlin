package kotlin.jvm
val <T> kotlin.reflect.KClass<T>.java: java.lang.Class<T> get() = null!!
val <T> java.lang.Class<T>.kotlin: kotlin.reflect.KClass<T> get() = null!!
val <T> T.javaClass: java.lang.Class<T> get() = null!!
val <T : Any> kotlin.reflect.KClass<T>.javaClass: java.lang.Class<kotlin.reflect.KClass<T>> get() = null!!
