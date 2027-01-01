package kotlin.jvm.internal

import kotlin.reflect.KDeclarationContainer
import kotlin.reflect.KMutableProperty2
import kotlin.reflect.KProperty2
import kotlin.reflect.jvm.internal.RuntimeProperty
import kotlin.reflect.jvm.internal.RuntimeProperty2Getter
import kotlin.reflect.jvm.internal.RuntimeProperty2Setter

abstract class MutablePropertyReference2(
    owner: java.lang.Class<*>, name: String, signature: String, flags: Int
) : RuntimeProperty(owner, name, signature, null, false), KMutableProperty2<Any?, Any?, Any?> {
    constructor() : this(Any::class.java, "", "", 0)

    override val getter: KProperty2.Getter<Any?, Any?, Any?> get() = RuntimeProperty2Getter(this)
    override val setter: KMutableProperty2.Setter<Any?, Any?, Any?> get() = RuntimeProperty2Setter(this)
    override fun invoke(receiver1: Any?, receiver2: Any?): Any? = get(receiver1, receiver2)
    override fun getDelegate(receiver1: Any?, receiver2: Any?): Any? = delegateFor(receiver1)
}

open class MutablePropertyReference2Impl : MutablePropertyReference2 {
    constructor(owner: KDeclarationContainer, name: String, signature: String) :
        super((owner as ClassReference<*>).jClass, name, signature, 0)
    constructor(owner: java.lang.Class<*>, name: String, signature: String, flags: Int) :
        super(owner, name, signature, flags)

    override fun get(receiver1: Any?, receiver2: Any?): Any? = readTwo(receiver1, receiver2)
    override fun set(receiver1: Any?, receiver2: Any?, value: Any?) { writeTwo(receiver1, receiver2, value) }
}
