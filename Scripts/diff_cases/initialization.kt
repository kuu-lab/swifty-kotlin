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

private open class NonvalIntBase(val transform: (Int) -> Int)
private class NonvalCapturing(offset: Int) : NonvalIntBase({ it + offset })
private class NonvalSecondary : NonvalIntBase {
    constructor(offset: Int) : super({ it + offset })
}
private class NonvalDelegating(val transform: (Int) -> Int) {
    constructor(offset: Int) : this(transform = { it + offset })
}
private class NonvalPropertyInit(offset: Int) {
    val f: (Int) -> Int = { it + offset }
}
private class NonvalInitBlock(offset: Int) {
    val f: (Int) -> Int
    init {
        f = { it + offset }
    }
}

private fun caseNonvalConstructorParameterCapture() {
    println(NonvalCapturing(3).transform(4))
    println(NonvalSecondary(3).transform(4))
    println(NonvalDelegating(5).transform(6))
    println(NonvalPropertyInit(7).f(8))
    println(NonvalInitBlock(9).f(10))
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

var SuperclassInitL = ""
private fun SuperclassInitLog(t: String) {
    SuperclassInitL += t + "\n"
}

private fun SuperclassInitLogValue(t: String): String {
    SuperclassInitLog(t)
    return t
}

// companion-only access (no instance created)
open class SuperclassInitB1 {
    init { SuperclassInitLog("B1.init#1") }
    companion object { init { SuperclassInitLog("B1.Companion") } }
    init { SuperclassInitLog("B1.init#2") }
}
class SuperclassInitA1 : SuperclassInitB1() {
    init { SuperclassInitLog("A1.init#1") }
    companion object { init { SuperclassInitLog("A1.Companion") } }
    init { SuperclassInitLog("A1.init#2") }
}

// instance creation (triggers both companions then instance inits)
open class SuperclassInitB2 {
    init { SuperclassInitLog("B2.init#1") }
    companion object { init { SuperclassInitLog("B2.Companion") } }
    init { SuperclassInitLog("B2.init#2") }
}
class SuperclassInitA2 : SuperclassInitB2() {
    init { SuperclassInitLog("A2.init#1") }
    companion object { init { SuperclassInitLog("A2.Companion") } }
    init { SuperclassInitLog("A2.init#2") }
}

// companion access then instance creation
open class SuperclassInitB3 {
    init { SuperclassInitLog("B3.init#1") }
    companion object { init { SuperclassInitLog("B3.Companion") } }
    init { SuperclassInitLog("B3.init#2") }
}
class SuperclassInitA3 : SuperclassInitB3() {
    init { SuperclassInitLog("A3.init#1") }
    companion object { init { SuperclassInitLog("A3.Companion") } }
    init { SuperclassInitLog("A3.init#2") }
}

// instance creation then companion access
open class SuperclassInitB4 {
    init { SuperclassInitLog("B4.init#1") }
    companion object { init { SuperclassInitLog("B4.Companion") } }
    init { SuperclassInitLog("B4.init#2") }
}
class SuperclassInitA4 : SuperclassInitB4() {
    init { SuperclassInitLog("A4.init#1") }
    companion object { init { SuperclassInitLog("A4.Companion") } }
    init { SuperclassInitLog("A4.init#2") }
}

// 3-level hierarchy with companion access only
open class SuperclassInitC5 {
    companion object { init { SuperclassInitLog("C5.Companion") } }
}
open class SuperclassInitB5 : SuperclassInitC5() {
    companion object { init { SuperclassInitLog("B5.Companion") } }
}
class SuperclassInitA5 : SuperclassInitB5() {
    companion object { init { SuperclassInitLog("A5.Companion") } }
}

// 3-level hierarchy with instance creation
open class SuperclassInitC6 {
    init { SuperclassInitLog("C6.init") }
    companion object { init { SuperclassInitLog("C6.Companion") } }
}
open class SuperclassInitB6 : SuperclassInitC6() {
    init { SuperclassInitLog("B6.init") }
    companion object { init { SuperclassInitLog("B6.Companion") } }
}
class SuperclassInitA6 : SuperclassInitB6() {
    init { SuperclassInitLog("A6.init") }
    companion object { init { SuperclassInitLog("A6.Companion") } }
}

// intermediate class with no companion, companion access only
open class SuperclassInitC7 {
    companion object { init { SuperclassInitLog("C7.Companion") } }
}
open class SuperclassInitB7 : SuperclassInitC7()
class SuperclassInitA7 : SuperclassInitB7() {
    companion object { init { SuperclassInitLog("A7.Companion") } }
}

// intermediate class with no companion; instance creation
open class SuperclassInitC8 {
    init { SuperclassInitLog("C8.init") }
    companion object { init { SuperclassInitLog("C8.Companion") } }
}
open class SuperclassInitB8 : SuperclassInitC8()
class SuperclassInitA8 : SuperclassInitB8() {
    init { SuperclassInitLog("A8.init") }
    companion object { init { SuperclassInitLog("A8.Companion") } }
}

// parent companion access and repeated child companion access
open class SuperclassInitB9 {
    companion object { init { SuperclassInitLog("B9.Companion") } }
}
class SuperclassInitA9 : SuperclassInitB9() {
    companion object { init { SuperclassInitLog("A9.Companion") } }
}

// named private parent companion
open class SuperclassInitB10 {
    private companion object Parent { init { SuperclassInitLog("B10.Parent") } }
}
class SuperclassInitA10 : SuperclassInitB10() {
    companion object Child { init { SuperclassInitLog("A10.Child") } }
}

// child companion initializer reads from parent companion
open class SuperclassInitB11 {
    companion object {
        val value = SuperclassInitLogValue("B11.Companion")
    }
}
class SuperclassInitA11 : SuperclassInitB11() {
    companion object {
        val value = SuperclassInitB11.value + "/" + SuperclassInitLogValue("A11.Companion")
    }
}

// superinterface companions are not superclass companions
interface SuperclassInitI12 {
    companion object { init { SuperclassInitLog("I12.Companion") } }
}
class SuperclassInitA12 : SuperclassInitI12 {
    companion object { init { SuperclassInitLog("A12.Companion") } }
}

// child companion object has its own superclass
open class SuperclassInitB13 {
    companion object { init { SuperclassInitLog("B13.Companion") } }
}
open class SuperclassInitCompanionBase13 {
    init { SuperclassInitLog("CompanionBase13.init") }
}
class SuperclassInitA13 : SuperclassInitB13() {
    companion object : SuperclassInitCompanionBase13() {
        init { SuperclassInitLog("A13.Companion") }
    }
}

// two intermediate classes with no companion
open class SuperclassInitC14 {
    companion object { init { SuperclassInitLog("C14.Companion") } }
}
open class SuperclassInitD14 : SuperclassInitC14()
open class SuperclassInitB14 : SuperclassInitD14()
class SuperclassInitA14 : SuperclassInitB14() {
    companion object { init { SuperclassInitLog("A14.Companion") } }
}

// superclass and superinterface both have companions
interface SuperclassInitI15 {
    companion object {
        val marker = SuperclassInitLogValue("I15.Companion")
    }
}
open class SuperclassInitB15 {
    companion object { init { SuperclassInitLog("B15.Companion") } }
}
class SuperclassInitA15 : SuperclassInitB15(), SuperclassInitI15 {
    companion object { init { SuperclassInitLog("A15.Companion") } }
}

// generic superclass
open class SuperclassInitB16<T> {
    companion object { init { SuperclassInitLog("B16.Companion") } }
}
class SuperclassInitA16 : SuperclassInitB16<String>() {
    companion object { init { SuperclassInitLog("A16.Companion") } }
}

fun SuperclassInitBox(): String {
    SuperclassInitL = ""
    SuperclassInitA1
    val r1 = SuperclassInitL
    if (r1 != "B1.Companion\nA1.Companion\n") return "fail test1: '" + r1 + "'"

    SuperclassInitL = ""
    SuperclassInitA2()
    val r2 = SuperclassInitL
    if (r2 != "B2.Companion\nA2.Companion\nB2.init#1\nB2.init#2\nA2.init#1\nA2.init#2\n") return "fail test2: '" + r2 + "'"

    SuperclassInitL = ""
    SuperclassInitA3
    SuperclassInitLog("--")
    SuperclassInitA3()
    val r3 = SuperclassInitL
    if (r3 != "B3.Companion\nA3.Companion\n--\nB3.init#1\nB3.init#2\nA3.init#1\nA3.init#2\n") return "fail test3: '" + r3 + "'"

    SuperclassInitL = ""
    SuperclassInitA4()
    SuperclassInitLog("--")
    SuperclassInitA4
    val r4 = SuperclassInitL
    if (r4 != "B4.Companion\nA4.Companion\nB4.init#1\nB4.init#2\nA4.init#1\nA4.init#2\n--\n") return "fail test4: '" + r4 + "'"

    SuperclassInitL = ""
    SuperclassInitA5
    val r5 = SuperclassInitL
    if (r5 != "C5.Companion\nB5.Companion\nA5.Companion\n") return "fail test5: '" + r5 + "'"

    SuperclassInitL = ""
    SuperclassInitA6()
    val r6 = SuperclassInitL
    if (r6 != "C6.Companion\nB6.Companion\nA6.Companion\nC6.init\nB6.init\nA6.init\n") return "fail test6: '" + r6 + "'"

    SuperclassInitL = ""
    SuperclassInitA7
    val r7 = SuperclassInitL
    if (r7 != "C7.Companion\nA7.Companion\n") return "fail test7: '" + r7 + "'"

    SuperclassInitL = ""
    SuperclassInitA8()
    val r8 = SuperclassInitL
    if (r8 != "C8.Companion\nA8.Companion\nC8.init\nA8.init\n") return "fail test8: '" + r8 + "'"

    SuperclassInitL = ""
    SuperclassInitB9
    SuperclassInitA9
    SuperclassInitA9
    SuperclassInitB9
    val r9 = SuperclassInitL
    if (r9 != "B9.Companion\nA9.Companion\n") return "fail test9: '" + r9 + "'"

    SuperclassInitL = ""
    SuperclassInitA10
    val r10 = SuperclassInitL
    if (r10 != "B10.Parent\nA10.Child\n") return "fail test10: '" + r10 + "'"

    SuperclassInitL = ""
    if (SuperclassInitA11.value != "B11.Companion/A11.Companion") return "fail test11 value: '" + SuperclassInitA11.value + "'"
    val r11 = SuperclassInitL
    if (r11 != "B11.Companion\nA11.Companion\n") return "fail test11: '" + r11 + "'"

    SuperclassInitL = ""
    SuperclassInitA12
    val r12 = SuperclassInitL
    if (r12 != "A12.Companion\n") return "fail test12: '" + r12 + "'"

    SuperclassInitL = ""
    SuperclassInitA13
    val r13 = SuperclassInitL
    if (r13 != "B13.Companion\nCompanionBase13.init\nA13.Companion\n") return "fail test13: '" + r13 + "'"

    SuperclassInitL = ""
    SuperclassInitA14
    val r14 = SuperclassInitL
    if (r14 != "C14.Companion\nA14.Companion\n") return "fail test14: '" + r14 + "'"

    SuperclassInitL = ""
    SuperclassInitA15
    SuperclassInitLog("--")
    if (SuperclassInitI15.marker != "I15.Companion") return "fail test15 marker"
    val r15 = SuperclassInitL
    if (r15 != "B15.Companion\nA15.Companion\n--\nI15.Companion\n") return "fail test15: '" + r15 + "'"

    SuperclassInitL = ""
    SuperclassInitA16
    val r16 = SuperclassInitL
    if (r16 != "B16.Companion\nA16.Companion\n") return "fail test16: '" + r16 + "'"

    return "OK"
}

private fun caseCompanionSuperclassInit() {
    println("[companion_superclass_initialization]")
    println(SuperclassInitBox())
}

var SuperinterfaceInitL = ""
private fun SuperinterfaceInitLog(t: String) {
    SuperinterfaceInitL += t + "\n"
}

// multiple interface inheritance
interface SuperinterfaceInitI1 {
    fun i() {}
    companion object { init { SuperinterfaceInitLog("I1.Companion") } }
}
interface SuperinterfaceInitJ1 {
    fun j() {}
    companion object { init { SuperinterfaceInitLog("J1.Companion") } }
}
interface SuperinterfaceInitK1 : SuperinterfaceInitI1 {
    fun k() {}
    companion object { init { SuperinterfaceInitLog("K1.Companion") } }
}
interface SuperinterfaceInitL1 : SuperinterfaceInitJ1 {
    fun SuperinterfaceInitL() {}
    companion object { init { SuperinterfaceInitLog("L1.Companion") } }
}
interface SuperinterfaceInitM1 {
    companion object { init { SuperinterfaceInitLog("M1.Companion") } }
}
open class SuperinterfaceInitB1 : SuperinterfaceInitJ1, SuperinterfaceInitK1 {
    companion object { init { SuperinterfaceInitLog("B1.Companion") } }
}
class SuperinterfaceInitA1: SuperinterfaceInitB1(), SuperinterfaceInitL1, SuperinterfaceInitM1 {
    companion object { init { SuperinterfaceInitLog("A1.Companion") } }
}

// multiple interface inheritance; with instance creation
interface SuperinterfaceInitI2 {
    fun i() {}
    companion object { init { SuperinterfaceInitLog("I2.Companion") } }
}
interface SuperinterfaceInitJ2 {
    fun j() {}
    companion object { init { SuperinterfaceInitLog("J2.Companion") } }
}
interface SuperinterfaceInitK2 : SuperinterfaceInitI2 {
    fun k() {}
    companion object { init { SuperinterfaceInitLog("K2.Companion") } }
}
interface SuperinterfaceInitL2 : SuperinterfaceInitJ2 {
    fun SuperinterfaceInitL() {}
    companion object { init { SuperinterfaceInitLog("L2.Companion") } }
}
interface SuperinterfaceInitM2 {
    companion object { init { SuperinterfaceInitLog("M2.Companion") } }
}
open class SuperinterfaceInitB2 : SuperinterfaceInitJ2, SuperinterfaceInitK2 {
    init { SuperinterfaceInitLog("B2.init") }
    companion object { init { SuperinterfaceInitLog("B2.Companion") } }
}
class SuperinterfaceInitA2: SuperinterfaceInitB2(), SuperinterfaceInitL2, SuperinterfaceInitM2 {
    init { SuperinterfaceInitLog("A2.init") }
    companion object { init { SuperinterfaceInitLog("A2.Companion") } }
}

// interface without non-abstract members extending one with
// non-abstract members: J3 is skipped while I3 initializes
interface SuperinterfaceInitI3 {
    fun foo() {}
    companion object { init { SuperinterfaceInitLog("I3.Companion") } }
}
interface SuperinterfaceInitJ3 : SuperinterfaceInitI3 {
    companion object { init { SuperinterfaceInitLog("J3.Companion") } }
}
class SuperinterfaceInitA3 : SuperinterfaceInitJ3 {
    companion object { init { SuperinterfaceInitLog("A3.Companion") } }
}

// same as test3 but with explicit access to J4 after A4
interface SuperinterfaceInitI4 {
    fun foo() {}
    companion object { init { SuperinterfaceInitLog("I4.Companion") } }
}
interface SuperinterfaceInitJ4 : SuperinterfaceInitI4 {
    companion object { init { SuperinterfaceInitLog("J4.Companion") } }
}
class SuperinterfaceInitA4 : SuperinterfaceInitJ4 {
    companion object { init { SuperinterfaceInitLog("A4.Companion") } }
}

// implementing the same interface multiple times through the chain
interface SuperinterfaceInitA5 {
    fun a() {}
    companion object { init { SuperinterfaceInitLog("A5.Companion") } }
}
interface SuperinterfaceInitB5 : SuperinterfaceInitA5 {
    fun b() {}
    companion object { init { SuperinterfaceInitLog("B5.Companion") } }
}
interface SuperinterfaceInitC5 : SuperinterfaceInitB5, SuperinterfaceInitA5 {
    fun c() {}
    companion object { init { SuperinterfaceInitLog("C5.Companion") } }
}
class SuperinterfaceInitD5 : SuperinterfaceInitC5, SuperinterfaceInitA5 {
    companion object { init { SuperinterfaceInitLog("D5.Companion") } }
}

interface SuperinterfaceInitI6 {
    val value: String get() = "I6"
    companion object { init { SuperinterfaceInitLog("I6.Companion") } }
}
interface SuperinterfaceInitJ6 : SuperinterfaceInitI6 {
    companion object { init { SuperinterfaceInitLog("J6.Companion") } }
}
class SuperinterfaceInitA6 : SuperinterfaceInitJ6 {
    companion object { init { SuperinterfaceInitLog("A6.Companion") } }
}

// an interface with only abstract members is not an init dependency
interface SuperinterfaceInitI7 {
    fun foo() {}
    companion object { init { SuperinterfaceInitLog("I7.Companion") } }
}
interface SuperinterfaceInitJ7 : SuperinterfaceInitI7 {
    fun bar()
    val value: Int
    companion object { init { SuperinterfaceInitLog("J7.Companion") } }
}
class SuperinterfaceInitA7 : SuperinterfaceInitJ7 {
    override fun bar() {}
    override val value: Int = 0
    companion object { init { SuperinterfaceInitLog("A7.Companion") } }
}

fun SuperinterfaceInitBox(): String {
    SuperinterfaceInitL = ""
    SuperinterfaceInitA1
    val r1 = SuperinterfaceInitL
    if (r1 != "J1.Companion\nI1.Companion\nK1.Companion\nB1.Companion\nL1.Companion\nA1.Companion\n") return "fail test1: '" + r1 + "'"

    SuperinterfaceInitL = ""
    SuperinterfaceInitA2()
    val r2 = SuperinterfaceInitL
    if (r2 != "J2.Companion\nI2.Companion\nK2.Companion\nB2.Companion\nL2.Companion\nA2.Companion\nB2.init\nA2.init\n") return "fail test2: '" + r2 + "'"

    SuperinterfaceInitL = ""
    SuperinterfaceInitA3
    val r3 = SuperinterfaceInitL
    if (r3 != "I3.Companion\nA3.Companion\n") return "fail test3: '" + r3 + "'"

    SuperinterfaceInitL = ""
    SuperinterfaceInitA4
    SuperinterfaceInitLog("--")
    SuperinterfaceInitJ4
    val r4 = SuperinterfaceInitL
    if (r4 != "I4.Companion\nA4.Companion\n--\nJ4.Companion\n") return "fail test4: '" + r4 + "'"

    SuperinterfaceInitL = ""
    SuperinterfaceInitD5
    val r5 = SuperinterfaceInitL
    if (r5 != "A5.Companion\nB5.Companion\nC5.Companion\nD5.Companion\n") return "fail test5: '" + r5 + "'"

    SuperinterfaceInitL = ""
    SuperinterfaceInitA6
    val r6 = SuperinterfaceInitL
    if (r6 != "I6.Companion\nA6.Companion\n") return "fail test6: '" + r6 + "'"

    SuperinterfaceInitL = ""
    SuperinterfaceInitA7
    val r7 = SuperinterfaceInitL
    if (r7 != "I7.Companion\nA7.Companion\n") return "fail test7: '" + r7 + "'"

    return "OK"
}

private fun caseCompanionSuperinterfaceInit() {
    println("[companion_superinterface_initialization]")
    println(SuperinterfaceInitBox())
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

private open class DefaultFieldWriteBase {
    open fun setup() {}
    init { setup() }
}

private val defaultFieldWritePlaceHolder = Any()

private class DefaultFieldWriteDerived : DefaultFieldWriteBase {
    constructor() : super()

    override fun setup() {
        xBool = true
        xByte = 1.toByte()
        xChar = 2.toChar()
        xShort = 3.toShort()
        xInt = 4
        xLong = 5L
        xFloat = 6.0f
        xDouble = 7.0
        xRef = defaultFieldWritePlaceHolder
    }

    var xBool = false
    var xByte = 0.toByte()
    var xChar = 0.toChar()
    var xShort = 0.toShort()
    var xInt = 0
    var xLong = 0L
    var xFloat = 0.0f
    var xDouble = 0.0
    var xRef: Any? = null
    var xNull: Any? = null
}

private class DefaultFieldWriteNonDefaultDerived : DefaultFieldWriteBase() {
    override fun setup() { value = 1 }
    var value = 42
    var negativeFloat = -0.0f
    var negativeDouble = -0.0
}

private fun defaultFieldWriteBox(): String {
    val d = DefaultFieldWriteDerived()
    if (d.xBool != true) return "fail Bool"
    if (d.xByte != 1.toByte()) return "fail Byte"
    if (d.xChar != 2.toChar()) return "fail Char"
    if (d.xShort != 3.toShort()) return "fail Short"
    if (d.xInt != 4) return "fail Int"
    if (d.xLong != 5L) return "fail Long"
    if (d.xFloat != 6.0f) return "fail Float"
    if (d.xDouble != 7.0) return "fail Double"
    if (d.xRef != defaultFieldWritePlaceHolder) return "fail Ref"
    if (d.xNull != null) return "fail nullable reference default"
    return "OK"
}

private fun caseDefaultFieldInitializersPreserveVirtualWrites() {
    print(defaultFieldWriteBox())
    val nonDefault = DefaultFieldWriteNonDefaultDerived()
    if (nonDefault.value != 42) print("fail non-default initializer")
    if (nonDefault.negativeFloat.toRawBits() != (-0.0f).toRawBits()) print("fail negative Float zero")
    if (nonDefault.negativeDouble.toRawBits() != (-0.0).toRawBits()) print("fail negative Double zero")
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
    caseCompanionSuperclassInit()
    caseCompanionSuperinterfaceInit()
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
    println("[nonval_constructor_parameter_capture]")
    caseNonvalConstructorParameterCapture()
    println("[top_level_initialization] ${caseTopLevelInitialization()}")
    println("[initialization_order] ${initializationEvents.joinToString(",")}")
    println("[NestedObjectProperties]")
    caseNestedObjectProperties()
    print("[default_field_initializers_preserve_virtual_writes] ")
    caseDefaultFieldInitializersPreserveVirtualWrites()
    println() // Separate the cases; the original case emits no trailing newline.
    println("[NestedObjectLazyInitialization]")
    caseNestedObjectLazyInitialization()
    println("[ConstructorCompanionInitBeforeArgs]")
    caseConstructorCompanionInitBeforeArgs()
    println("[superclass_initialization_order] ${caseSuperclassInitializationOrder()}")
}
