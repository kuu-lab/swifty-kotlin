package java.lang
class Class<T> : java.lang.reflect.Type, java.lang.reflect.GenericDeclaration {
    val name: kotlin.String get() = ""
    val simpleName: kotlin.String get() = ""
    val isAnnotation: Boolean get() = false
    val enumConstants: Array<T>? get() = null
    external fun isArray(): Boolean
    external fun getComponentType(): Class<*>?
    external fun getClassLoader(): java.lang.ClassLoader?
    external fun isInterface(): Boolean
    external fun isAnnotation(): Boolean
    external fun getDeclaredClasses(): Array<Class<*>>
    external fun getDeclaringClass(): Class<*>?
    external fun getDeclaredMethods(): Array<java.lang.reflect.Method>
    external fun getDeclaredFields(): Array<java.lang.reflect.Field>
    external fun getSuperclass(): Class<in T>?
    external fun getTypeParameters(): Array<java.lang.reflect.TypeVariable<Class<T>>>
    external fun getGenericSuperclass(): java.lang.reflect.Type?
    external fun getInterfaces(): Array<Class<*>>
    external fun getGenericInterfaces(): Array<java.lang.reflect.Type>
    external fun isInstance(value: Any?): Boolean
    fun isAssignableFrom(type: Class<*>): Boolean = false
    fun getDeclaredField(name: kotlin.String): java.lang.reflect.Field = null!!
    fun <A: Annotation> getAnnotation(annotationClass: Class<A>): A? = null
    fun <A: Annotation> getAnnotationsByType(annotationClass: Class<A>): Array<A> = null!!
}
