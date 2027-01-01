package kotlin.reflect
interface KAnnotatedElement { val annotations: List<Annotation> }
interface KCallable<out R>: KAnnotatedElement {
    val visibility: KVisibility?
    val isFinal: Boolean
    val isOpen: Boolean
    val isAbstract: Boolean
    val isSuspend: Boolean
    val typeParameters: List<KTypeParameter>
    val name: String
    val parameters: List<KParameter>
    val returnType: KType
    fun call(vararg args: Any?): R
    fun callBy(args: Map<KParameter, Any?>): R
}
interface KFunction<out R>: KCallable<R>, kotlin.Function<R> { val isInline: Boolean; val isOperator: Boolean; val isInfix: Boolean; val isExternal: Boolean; override val isSuspend: Boolean }
interface KProperty<out V>: KCallable<V> {
    val isLateinit: Boolean
    val isConst: Boolean
    val getter: Getter<V>
    interface Accessor<out V> { val property: KProperty<V> }
    interface Getter<out V>: Accessor<V>, KFunction<V>
}
interface KMutableProperty<V>: KProperty<V> {
    val setter: Setter<V>
    interface Setter<V>: KProperty.Accessor<V>, KFunction<Unit> { override val property: KProperty<V> }
}
interface KProperty0<out V>: KProperty<V>, () -> V {
    fun get(): V
    fun getDelegate(): Any?
    override val getter: Getter<V>
    interface Getter<out V>: KProperty.Getter<V>, () -> V
}
interface KProperty1<T, out V>: KProperty<V>, (T) -> V {
    fun get(receiver: T): V
    fun getDelegate(receiver: T): Any?
    override val getter: Getter<T, V>
    interface Getter<T, out V>: KProperty.Getter<V>, (T) -> V
}
interface KProperty2<D, E, out V>: KProperty<V>, (D, E) -> V {
    fun get(receiver1: D, receiver2: E): V
    fun getDelegate(receiver1: D, receiver2: E): Any?
    override val getter: Getter<D, E, V>
    interface Getter<D, E, out V>: KProperty.Getter<V>, (D, E) -> V
}
interface KMutableProperty0<V>: KProperty0<V>, KMutableProperty<V> {
    fun set(value: V)
    override val setter: Setter<V>
    interface Setter<V>: KMutableProperty.Setter<V>, (V) -> Unit
}
interface KMutableProperty1<T, V>: KProperty1<T, V>, KMutableProperty<V> {
    fun set(receiver: T, value: V)
    override val setter: Setter<T, V>
    interface Setter<T, V>: KMutableProperty.Setter<V>, (T, V) -> Unit
}
interface KMutableProperty2<D, E, V>: KProperty2<D, E, V>, KMutableProperty<V> {
    fun set(receiver1: D, receiver2: E, value: V)
    override val setter: Setter<D, E, V>
    interface Setter<D, E, V>: KMutableProperty.Setter<V>, (D, E, V) -> Unit
}
interface KClassifier
interface KDeclarationContainer {
    val members: Collection<KCallable<*>>
}

interface KClass<T : Any>: KAnnotatedElement, KClassifier, KDeclarationContainer {
    val visibility: KVisibility?
    val simpleName: String?
    val qualifiedName: String?
    val supertypes: List<KType>
    val typeParameters: List<KTypeParameter>
    val constructors: Collection<KFunction<T>>
    val sealedSubclasses: List<KClass<out T>>
    val nestedClasses: Collection<KClass<*>>
    val objectInstance: T?
    val isFinal: Boolean; val isOpen: Boolean; val isAbstract: Boolean; val isSealed: Boolean
    val isData: Boolean; val isInner: Boolean; val isCompanion: Boolean; val isFun: Boolean; val isValue: Boolean
    fun isInstance(value: Any?): Boolean
}
interface KType: KAnnotatedElement {
    val classifier: KClassifier?
    val arguments: List<KTypeProjection>
    val isMarkedNullable: Boolean
}
enum class KVariance { INVARIANT, IN, OUT }
data class KTypeProjection(val variance: KVariance?, val type: KType?) {
    companion object {
        val STAR: KTypeProjection get() = null!!
        fun invariant(type: KType): KTypeProjection = null!!
        fun contravariant(type: KType): KTypeProjection = null!!
        fun covariant(type: KType): KTypeProjection = null!!
    }
}
interface KParameter: KAnnotatedElement {
    val name: String?
    val type: KType
    val index: Int
    val isOptional: Boolean
    val isVararg: Boolean
    val kind: Kind

    enum class Kind {
        INSTANCE,
        @ExperimentalContextParameters CONTEXT,
        EXTENSION_RECEIVER,
        VALUE
    }
}
interface KTypeParameter: KClassifier { val name: String; val isReified: Boolean; val upperBounds: List<KType>; val variance: KVariance }
