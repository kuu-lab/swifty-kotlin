// KType reflection ordering of enclosing type arguments: owner tiles reflect
// innermost-first after the inner class's own arguments, non-generic owners
// contribute nothing, and projections keep their variance.
@file:OptIn(ExperimentalStdlibApi::class)
import kotlin.reflect.typeOf

class Outer<A> {
    inner class Middle<B> {
        inner class Inner<C>
    }
    inner class NonGenericMiddle {
        inner class InnerNC<C>
    }
}

fun main() {
    val multi = typeOf<Outer<String>.Middle<Double>.Inner<Int>>()
    println(multi.arguments.size)
    multi.arguments.forEach { println(it.type) }

    val zeroArityMiddle = typeOf<Outer<String>.NonGenericMiddle.InnerNC<Int>>()
    println(zeroArityMiddle.arguments.size)
    zeroArityMiddle.arguments.forEach { println(it.type) }

    val projected = typeOf<Outer<out String>.Middle<in Double>.Inner<Int?>>()
    projected.arguments.forEach { println(it.variance) }
    projected.arguments.forEach { println(it.type) }

    val star = typeOf<Outer<*>.Middle<Double>.Inner<Int>>()
    star.arguments.forEach { println(it.type) }

    val nested = typeOf<Outer<List<String>>.Middle<Double>.Inner<Map<String, Int>>>()
    nested.arguments.forEach { println(it.type) }
}
