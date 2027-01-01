class NestedInitBag {
    object M {
        val m = 5
    }
}

fun nestedInitUseNested() = NestedInitBag.M.m

private fun caseNestedObjectProperties() {
    println(nestedInitUseNested())
}

class NestedInitHolder {
    fun read() = M.read()

    object M {
        val number = 5
        val label = "ready"
        var count = 3
        init { println("M init") }
        fun read() = label + ":" + number + ":" + count
    }
}

object NestedInitOuter {
    init { println("Outer init") }
    fun read() = N.n
    object N {
        val n = 7
        init { println("N init") }
    }
}

class NestedInitLayers {
    class Middle {
        object Deep {
            val value = 9
            init { println("Deep init") }
        }
    }
}

class NestedInitConstants {
    object Values {
        const val C = 11
        val value = 12
        init { println("Values init") }
    }
}

class NestedInitUnused {
    object Never {
        init { println("unused init") }
    }
}


private fun caseNestedObjectLazyInitialization() {
    println(NestedInitConstants.Values.C)
    println("before non-const")
    println(NestedInitHolder().read())
    NestedInitHolder.M.count += 1
    println(NestedInitHolder.M.read())
    println(NestedInitHolder.M === NestedInitHolder.M)
    println(NestedInitOuter.N.n)
    println(NestedInitOuter.read())
    println(NestedInitLayers.Middle.Deep.value)
    println(NestedInitLayers.Middle.Deep.value)
    println(NestedInitConstants.Values.value)
    println(NestedInitConstants.Values.C)
    println(NestedInitConstants.Values.value)
}

private open class InitNestedReceiverBase(val s: String)
private object InitNestedReceiverHost {
    class Derived : InitNestedReceiverBase(this.foo())
    fun foo() = "OK"
}
private fun caseNestedSuperConstructorObjectReceiver() { println(InitNestedReceiverHost.Derived().s) }


private open class NestedCtorBase(val v: Int)
private class NestedCtorOuter { object N : NestedCtorBase(9) }
private fun caseNestedObjectSuperCtorArgs() {
    println(NestedCtorOuter.N.v)
    println(NestedCtorOuter.N is NestedCtorBase)
}

private open class NestedInterfaceCtorBase(val v: Int)
private interface NestedCtorTag { fun tag(): String }
private class NestedInterfaceCtorOuter {
    object M : NestedInterfaceCtorBase(5), NestedCtorTag { override fun tag(): String = "M" }
}
private open class AnonymousSuperArgumentSnapshot(val first: Int, val second: Int)

private fun caseAnonymousSuperArgumentSnapshot() {
    var operand = 10
    val changed = object : AnonymousSuperArgumentSnapshot(
        operand, if (operand == 10) { operand = 20; 15 } else 0
    ) {}
    println("anonymous_super=${changed.first}:${changed.second}:$operand")
    val stable = object : AnonymousSuperArgumentSnapshot(operand, 15) {}
    println("anonymous_super_control=${stable.first}:${stable.second}:$operand")
}

private fun caseNestedObjectIfaceSuperCtor() {
    println(NestedInterfaceCtorOuter.M.v)
    println(NestedInterfaceCtorOuter.M.tag())
    println(NestedInterfaceCtorOuter.M is NestedCtorTag)
}

private open class NestedAccessBase(val flag: Boolean, val num: Int)
private class NestedAccessHolder {
    object O : NestedAccessBase(true, 42)
    fun check() { println("${O.flag} ${O.num}") }
}
private class NestedAccessHolder2 {
    object O2 : NestedAccessBase(true, 43) { val own = "mine" }
    fun check2() { println("${O2.flag} ${O2.num} ${O2.own}") }
}
private object NestedAccessOuter {
    object O3 : NestedAccessBase(true, 44)
    fun check3() { println("${O3.flag} ${O3.num}") }
}
private fun caseNestedObjectFirstMemberAccess() {
    NestedAccessHolder().check()
    NestedAccessHolder2().check2()
    NestedAccessOuter.check3()
}


// Source port of JetBrains Kotlin compiler/testData/diagnostics/tests/inner/nestedClassInObject.kt
// at commit 679366a83f99851b42f64795f10ed803ff011c73, with execution controls.
object NestedSingletonScopeObject {
    class NestedClass {
        fun test() {
            outerFun()
            outerVal
            OuterObject
            OuterClass()
        }
    }

    fun outerFun() {}
    val outerVal = 4
    object OuterObject
    class OuterClass
}

object NestedSingletonScopeOwner {
    fun answer(): Int = 1
    fun answerFromBody(): Int = answer()

    class Nested {
        fun answerFromOwner(): Int = answer()
        fun inferredAnswerFromOwner() = answer()
        fun qualifiedAnswer(): Int = NestedSingletonScopeOwner.answer()
        val answerAtInitialization: Int = answer()
    }
}

class NestedSingletonScopeRegularOwner {
    fun answer(): Int = 2

    class Nested {
        fun qualifiedAnswer(owner: NestedSingletonScopeRegularOwner): Int = owner.answer()
    }
}

class NestedSingletonScopeInstanceOwner {
    fun answer(): Int = 3

    inner class Nested {
        fun answerFromOwner(): Int = answer()
    }
}

fun nestedSingletonScopeBox(): String {
    NestedSingletonScopeObject.NestedClass().test()
    val nested = NestedSingletonScopeOwner.Nested()
    val inner = NestedSingletonScopeInstanceOwner().Nested()
    return if (
        nested.answerFromOwner() == 1 &&
        nested.inferredAnswerFromOwner() == 1 &&
        nested.answerAtInitialization == 1 &&
        nested.qualifiedAnswer() == 1 &&
        NestedSingletonScopeOwner.answer() == 1 &&
        NestedSingletonScopeOwner.answerFromBody() == 1 &&
        NestedSingletonScopeRegularOwner.Nested().qualifiedAnswer(NestedSingletonScopeRegularOwner()) == 2 &&
        inner.answerFromOwner() == 3
    ) "OK" else "FAIL"
}

private fun caseNestedSingletonScope() {
    println(nestedSingletonScopeBox())
    println(NestedSingletonScopeOwner.Nested().answerFromOwner())
}


private class InnerArgumentSnapshotOwner(val label: Int) {
    inner class Record(val first: Int, val second: Int) {
        fun outerLabel(): Int = label
    }
}

private fun caseInnerConstructorArgumentSnapshot() {
    val owner = InnerArgumentSnapshotOwner(99)
    var operand = 10
    val positional = owner.Record(operand, if (operand == 10) { operand = 20; 15 } else 0)
    println("inner_positional=${positional.first}:${positional.second}:${positional.outerLabel()}:$operand")

    operand = 10
    val named = owner.Record(second = operand, first = if (operand == 10) { operand = 20; 15 } else 0)
    println("inner_named=${named.first}:${named.second}:${named.outerLabel()}:$operand")

    val stable = owner.Record(operand, 15)
    println("inner_control=${stable.first}:${stable.second}:${stable.outerLabel()}")
}

private class NestedArgumentSnapshotOwner {
    class Record(val first: Int, val second: Long = 15L)
}

private fun caseNestedConstructorArgumentSnapshot() {
    var operand = 10
    val positional = NestedArgumentSnapshotOwner.Record(operand, if (operand == 10) { operand = 20; 15L } else 0L)
    println("nested_positional=${positional.first}:${positional.second}:$operand")

    var other = 10L
    val named = NestedArgumentSnapshotOwner.Record(second = other, first = if (other == 10L) { other = 20L; 15 } else 0)
    println("nested_named=${named.first}:${named.second}:$other")

    val stable = NestedArgumentSnapshotOwner.Record(operand, other)
    println("nested_control=${stable.first}:${stable.second}")
    val defaulted = NestedArgumentSnapshotOwner.Record(operand)
    println("nested_default=${defaulted.first}:${defaulted.second}")
}

fun main() {
    caseNestedSingletonScope()
    println("[inner_constructor_argument_snapshot]")
    caseInnerConstructorArgumentSnapshot()
    println("[nested_constructor_argument_snapshot]")
    caseNestedConstructorArgumentSnapshot()
    println("[nested_super_constructor_object_receiver]")
    caseNestedSuperConstructorObjectReceiver()
    println("[NestedObjectProperties]")
    caseNestedObjectProperties()
    println("[NestedObjectLazyInitialization]")
    caseNestedObjectLazyInitialization()
    println("[nested_object_super_ctor_args]")
    caseNestedObjectSuperCtorArgs()
    println("[anonymous_super_argument_snapshot]")
    caseAnonymousSuperArgumentSnapshot()
    println("[nested_object_iface_super_ctor]")
    caseNestedObjectIfaceSuperCtor()
    println("[nested_object_first_member_access]")
    caseNestedObjectFirstMemberAccess()
}
