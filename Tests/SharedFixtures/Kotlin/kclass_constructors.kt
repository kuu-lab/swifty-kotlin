package sample

import kotlin.reflect.KClass
import kotlin.reflect.KFunction

class Box(val value: Int)

fun KClass<*>.constructors(): String = "function"

fun ctorLiteral(): Collection<KFunction<Box>> = Box::class.constructors
fun ctorValue(box: Box): Collection<KFunction<Box>> = box::class.constructors
fun <T : Any> ctorGeneric(k: KClass<T>): Collection<KFunction<T>> = k.constructors
fun ctorProjected(k: KClass<out Box>): Collection<KFunction<Box>> = k.constructors
fun ctorStar(k: KClass<*>): Collection<KFunction<Any>> = k.constructors
fun ctorIn(k: KClass<in Box>): Collection<KFunction<Any>> = k.constructors
fun ctorSafe(k: KClass<Box>?): Collection<KFunction<Box>>? = k?.constructors
fun KClass<Box>.ctorImplicit(): Collection<KFunction<Box>> = constructors

fun ctorFunction(): String = Box::class.constructors()
fun ctorTypedFunction(k: KClass<Box>): String = k.constructors()
fun ctorSafeFunction(k: KClass<Box>?): String? = k?.constructors()
fun KClass<Box>.ctorImplicitFunction(): String = constructors()

fun main() {
    val klass = Box::class
    println(ctorLiteral().size)
    val constructor: KFunction<Box> = klass.ctorImplicit().single()
    val box: Box = constructor.call(42)
    println(box.value)
    println(ctorValue(box).size)
    println(ctorGeneric(klass).size)
    println(ctorProjected(klass).size)
    println(ctorStar(klass).size)
    println(ctorIn(klass).size)
    println(ctorSafe(klass)?.size)
    println(ctorSafe(null) == null)
    println(ctorFunction())
    println(ctorTypedFunction(klass))
    println(ctorSafeFunction(null) == null)
    println(klass.ctorImplicitFunction())
}
