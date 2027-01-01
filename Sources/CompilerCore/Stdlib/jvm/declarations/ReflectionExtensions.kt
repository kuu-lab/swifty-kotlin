package kotlin.reflect.full
val <T : Any> kotlin.reflect.KClass<T>.memberProperties: Collection<kotlin.reflect.KProperty1<T, *>> get() = null!!
val <T : Any> kotlin.reflect.KClass<T>.memberFunctions: Collection<kotlin.reflect.KFunction<*>> get() = null!!
fun <T : Any> kotlin.reflect.KClass<T>.cast(value: Any?): T = null!!
fun <T : Any> kotlin.reflect.KClass<T>.safeCast(value: Any?): T? = null!!
fun <T: Any> kotlin.reflect.KClass<T>.createInstance(): T = null!!
fun kotlin.reflect.KClass<*>.isSubclassOf(base: kotlin.reflect.KClass<*>): Boolean = null!!
fun kotlin.reflect.KClass<*>.isSuperclassOf(derived: kotlin.reflect.KClass<*>): Boolean = null!!
val kotlin.reflect.KClass<*>.superclasses: List<kotlin.reflect.KClass<*>> get() = null!!
inline fun <reified T: Annotation> kotlin.reflect.KAnnotatedElement.findAnnotation(): T? = null
inline fun <reified T: Annotation> kotlin.reflect.KAnnotatedElement.findAnnotations(): List<T> = null!!
