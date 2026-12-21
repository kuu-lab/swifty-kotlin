private val initializationEvents = mutableListOf<String>()

private fun recordInitialization(name: String): String {
    initializationEvents += name
    return name
}

private val firstValue = recordInitialization("first")
private val secondValue = recordInitialization("second")

private object InitializationHolder {
    val value = recordInitialization("object")
}

private val thirdValue = recordInitialization("third:${InitializationHolder.value}")

private val classInitializationEvents = mutableListOf<String>()

private open class InitializationBase {
    init { classInitializationEvents += "base" }
}

private class InitializationChild : InitializationBase() {
    init { classInitializationEvents += "child" }
}

private fun caseTopLevelInitialization(): String = listOf(firstValue, secondValue, thirdValue).joinToString("|")

open class SuperInitCapture1Base(val fn: () -> String)
private fun caseSuperConstructorClosureCapture1() {
    val o = "O"
    class Local(k: String) : SuperInitCapture1Base({ o + k })
    println(Local("K").fn())
}

open class SuperInitCapture2Base(val fn: () -> String)
class SuperInitCapture2Outer(val ok: String) {
    inner class Inner : SuperInitCapture2Base({ ok })
}
private fun caseSuperConstructorClosureCapture2() { println(SuperInitCapture2Outer("OK").Inner().fn()) }

open class SuperInitCapture3Base(val fn: () -> String)
class SuperInitCapture3Outer(val ok: String) {
    inner class Inner : SuperInitCapture3Base {
        constructor() : super({ ok })
    }
}
private fun caseSuperConstructorClosureCapture3() { println(SuperInitCapture3Outer("OK").Inner().fn()) }

open class SuperInitCapture4Base(val fn: () -> String)
class SuperInitCapture4Outer(val ok: String) {
    inner class Inner : SuperInitCapture4Base({
        val callback = { ok }
        callback()
    })
}
private fun caseSuperConstructorClosureCapture4() { println(SuperInitCapture4Outer("OK").Inner().fn()) }

open class SuperInitCapture5Holder(val fn: () -> String)
open class SuperInitCapture5Wrapper(val holder: SuperInitCapture5Holder)
class SuperInitCapture5Outer(val value: String) {
    inner class Inner : SuperInitCapture5Wrapper(SuperInitCapture5Holder({ value }))
}
private fun caseSuperConstructorClosureCapture5() { println(SuperInitCapture5Outer("OK").Inner().holder.fn()) }

interface SuperInitCapture6Callback { fun invoke(): String }
open class SuperInitCapture6Base(val callback: SuperInitCapture6Callback)
class SuperInitCapture6Outer(val ok: String) {
    inner class Inner : SuperInitCapture6Base(object : SuperInitCapture6Callback {
        override fun invoke() = ok
    })
}
private fun caseSuperConstructorClosureCapture6() { println(SuperInitCapture6Outer("OK").Inner().callback.invoke()) }

open class SuperInitCapture7Base(val fn: () -> Char)
fun makeSuperInitCapture7(value: Char): SuperInitCapture7Base = object : SuperInitCapture7Base({ value }) {}
private fun caseSuperConstructorClosureCapture7() { println(if (makeSuperInitCapture7('K').fn() == 'K') "OK" else "FAIL") }

open class SuperInitCapture8Base(val first: () -> String, val second: () -> String)
private fun caseSuperConstructorClosureCapture8() {
    val x = "x"
    class Local(y: String) : SuperInitCapture8Base({ x + y }, { y + x })
    val local = Local("y")
    println(if (local.first() == "xy" && local.second() == "yx") "OK" else "FAIL")
}

open class SuperInitCapture9Base(val fn: () -> String)
private fun caseSuperConstructorClosureCapture9() {
    class Local(val ok: String) {
        inner class Inner : SuperInitCapture9Base({ ok })
    }
    println(Local("OK").Inner().fn())
}

open class SuperInitCapture10Base(val callback: () -> String)
class SuperInitCapture10Outer {
    val ok = "OK"
    inner class Inner : SuperInitCapture10Base(
        run {
            val x = ok
            { x }
        }
    )
}
private fun caseSuperConstructorInlineLambdaOuterCapture() { println(SuperInitCapture10Outer().Inner().callback()) }

open class SuperInitCapture11Base(val fn: () -> String)
private fun caseSuperConstructorNestedLocalCapture() {
    val o = "O"
    class Local {
        inner class Inner(k: String) : SuperInitCapture11Base({ o + k })
    }
    println(Local().Inner("K").fn())
}

abstract class SuperInitCapture12Base(val fn: () -> SuperInitCapture12Test)
enum class SuperInitCapture12Test(val ok: String) {
    TEST("OK") {
        inner class Inner : SuperInitCapture12Base({ TEST })
        override val base: SuperInitCapture12Base get() = Inner()
    };
    abstract val base: SuperInitCapture12Base
}
private fun caseSuperConstructorEnumEntryCapture() { println(SuperInitCapture12Test.TEST.base.fn().ok) }

open class SuperInitCapture13Outer(val ok: String) {
    inner class Inner : SuperInitCapture13Outer {
        constructor() : super({ ok }())
    }
}
private fun caseSuperConstructorOuterPropertyCapture() { println(SuperInitCapture13Outer("K").Inner().ok) }

open class SuperInitCapture14Base(val fn: () -> String)
fun makeSuperInitCapture14(): SuperInitCapture14Base {
    val x = "O"
    fun localFn() = x
    class Local(y: String) : SuperInitCapture14Base({ localFn() + y })
    return Local("K")
}
private fun caseSuperConstructorLocalFunctionCapture() { println(makeSuperInitCapture14().fn()) }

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

// Adapted from Kotlin 2.3.10 compiler/testData/codegen/box/constructorCall/regularConstructorCallEvaluationOrder.kt.
var nestedCtorOrderLog = ""

fun <T> nestedCtorOrderLogged(msg: String, value: T): T {
    nestedCtorOrderLog += msg
    return value
}

class NestedCtorOrderFoo(i: Int, j: Int) {
    init {
        nestedCtorOrderLog += "<init>"
    }

    companion object {
        init {
            nestedCtorOrderLog += "<clinit>"
        }
    }
}

fun nestedCtorOrderBox(): String {
    NestedCtorOrderFoo(nestedCtorOrderLogged("i", 1), nestedCtorOrderLogged("j", 2))
    val result = nestedCtorOrderLog
    return if (result == "<clinit>ij<init>") "OK" else "Fail: '$result'"
}

var nestedCtorOrderEvents = ""

fun nestedCtorOrderRecord(label: String): Int {
    nestedCtorOrderEvents += label
    return 1
}

class NestedCtorOrdered(first: Int, second: Int) {
    companion object {
        init {
            nestedCtorOrderEvents += "C"
        }
    }

    init {
        nestedCtorOrderEvents += "I"
    }
}

class NestedCtorPlain(value: Int) {
    init {
        nestedCtorOrderEvents += "I"
    }
}

class NestedCtorExplicitOrdered(value: Int) {
    companion object {
        init {
            nestedCtorOrderEvents += "C"
        }
    }

    init {
        nestedCtorOrderEvents += "I"
    }
}

private fun caseConstructorCompanionInitBeforeArgs() {
    println(nestedCtorOrderBox())

    nestedCtorOrderEvents = ""
    NestedCtorOrdered(nestedCtorOrderRecord("A"), nestedCtorOrderRecord("B"))
    val first = nestedCtorOrderEvents
    NestedCtorOrdered(nestedCtorOrderRecord("C"), nestedCtorOrderRecord("D"))
    val repeated = nestedCtorOrderEvents

    nestedCtorOrderEvents = ""
    NestedCtorPlain(nestedCtorOrderRecord("P"))
    val noCompanion = nestedCtorOrderEvents

    nestedCtorOrderEvents = ""
    NestedCtorExplicitOrdered.Companion
    NestedCtorExplicitOrdered(nestedCtorOrderRecord("X"))
    val afterExplicit = nestedCtorOrderEvents

    println("$first|$repeated|$noCompanion|$afterExplicit")
}

private fun caseSuperclassInitializationOrder(): String {
    classInitializationEvents.clear()
    InitializationChild()
    return classInitializationEvents.joinToString(",")
}

fun main() {
    println("[super_constructor_closure_capture1]")
    caseSuperConstructorClosureCapture1()
    println("[super_constructor_closure_capture2]")
    caseSuperConstructorClosureCapture2()
    println("[super_constructor_closure_capture3]")
    caseSuperConstructorClosureCapture3()
    println("[super_constructor_closure_capture4]")
    caseSuperConstructorClosureCapture4()
    println("[super_constructor_closure_capture5]")
    caseSuperConstructorClosureCapture5()
    println("[super_constructor_closure_capture6]")
    caseSuperConstructorClosureCapture6()
    println("[super_constructor_closure_capture7]")
    caseSuperConstructorClosureCapture7()
    println("[super_constructor_closure_capture8]")
    caseSuperConstructorClosureCapture8()
    println("[super_constructor_closure_capture9]")
    caseSuperConstructorClosureCapture9()
    println("[super_constructor_inline_lambda_outer_capture]")
    caseSuperConstructorInlineLambdaOuterCapture()
    println("[super_constructor_nested_local_capture]")
    caseSuperConstructorNestedLocalCapture()
    println("[super_constructor_enum_entry_capture]")
    caseSuperConstructorEnumEntryCapture()
    println("[super_constructor_outer_property_capture]")
    caseSuperConstructorOuterPropertyCapture()
    println("[super_constructor_local_function_capture]")
    caseSuperConstructorLocalFunctionCapture()
    println("[top_level_initialization] ${caseTopLevelInitialization()}")
    println("[initialization_order] ${initializationEvents.joinToString(",")}")
    println("[NestedObjectProperties]")
    caseNestedObjectProperties()
    println("[NestedObjectLazyInitialization]")
    caseNestedObjectLazyInitialization()
    println("[ConstructorCompanionInitBeforeArgs]")
    caseConstructorCompanionInitBeforeArgs()
    println("[superclass_initialization_order] ${caseSuperclassInitializationOrder()}")
}
