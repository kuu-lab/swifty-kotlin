import java.nio.charset.Charset
import kotlin.enumValueOf
import kotlin.enumValueOf as namedEnumValue
import kotlin.enums.EnumEntries
import kotlin.enums.enumEntries
import kotlin.enums.enumEntries as reifiedEntries

// A source declaration named like the stdlib class must keep its own constructor.
class ArrayList(val value: Int)

private fun caseUserArrayListConstructor() {
    println(ArrayList(7).value)
}

enum class Color { RED, GREEN, BLUE }

private inline fun <reified T : Enum<T>> reifiedValue(name: String): T = namedEnumValue<T>(name)

private enum class CapturedEntriesEmpty

private inline fun <reified T : Enum<T>> capturedEntries(): () -> EnumEntries<T> =
    { reifiedEntries<T>() }

private fun caseEnumValueOfAndValues() {
    println(enumValueOf<Color>(name = "GREEN").name)
    println(reifiedValue<Color>("BLUE").name)
    try {
        reifiedValue<Color>("MISSING")
    } catch (e: IllegalArgumentException) {
        println(e.message ?: "null")
    }
    val values = enumValues<Color>()
    println(values.size)
    println(values.get(0))
    println(values.get(1))
    val entries = capturedEntries<Color>()()
    println(entries[1].name)
    println(entries === Color.entries)
    println(capturedEntries<CapturedEntriesEmpty>()() === CapturedEntriesEmpty.entries)
}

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

// KUU-2385: constructor-body writes must update the instance backing field read by a custom getter.
class A {
    val value: String
        get() = field + "K"
    constructor(o: String) {
        value = o
    }
}

class Secondary {
    val value: String get() = field + "K"
    constructor(input: String) { value = input }
}

class Primary(input: String) {
    val value: String = input
        get() = field + "K"
}

class InitBlock(input: String) {
    val value: String get() = field + "K"
    init { value = input }
}

class SecondaryAuto {
    val value: String
    constructor(input: String) { value = input }
}

class SecondarySetter {
    var value: String = "I"
        get() = field + "K"
        set(value) { field = value + "S" }
    constructor(input: String) { value = input }
}

class InitSetter(input: String) {
    var value: String = "I"
        get() = field + "K"
        set(value) { field = value + "S" }
    init { value = input }
}

class DefaultSetter(input: String) {
    var value: String = input
        get() = field + "K"
}

private fun box() = A("O").value

private fun caseSecondaryConstructorCustomGetterBackingField() {
    println(box())
    println(listOf(
        Secondary("A").value,
        Secondary("B").value,
        Primary("O").value,
        InitBlock("O").value,
        SecondaryAuto("O").value,
        SecondarySetter("O").value,
        InitSetter("O").value,
        DefaultSetter("O").value
    ).joinToString("|"))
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

private open class InitInheritedBase(val label: String) {
    var counter: Int = 7
    init { counter = counter + 1 }
}

private class InitInheritedChild(label: String, val extra: Int) : InitInheritedBase(label) {
    var own: Int = 3
}

private fun caseSubclassInheritedInitializers() {
    val child = InitInheritedChild("root", 5)
    println(child.label)
    println(child.counter)
    println(child.extra)
    println(child.own)
}

private open class InitSecondaryCounter {
    var hits: Int = 2
}

private class InitSecondaryOnly : InitSecondaryCounter {
    var name: String = "secondary"

    constructor() : super() { hits = hits + 5 }

    constructor(extra: Int) : this() { hits = hits + extra }
}

private fun caseSecondaryConstructorBodyInitializers() {
    val secondary = InitSecondaryOnly()
    println(secondary.hits)
    println(secondary.name)
    println(InitSecondaryOnly(10).hits)
}

private class InitDelegationBox {
    val total: Int

    constructor(seed: Int) : this(seed, 0)

    constructor(a: Int, b: Int) {
        total = a + b
    }
}

private fun caseConstructorDelegationSiblingOverload() {
    println(InitDelegationBox(42).total)
}

private open class InitNestedReceiverBase(val s: String)
private object InitNestedReceiverHost {
    class Derived : InitNestedReceiverBase(this.foo())
    fun foo() = "OK"
}
private fun caseNestedSuperConstructorObjectReceiver() { println(InitNestedReceiverHost.Derived().s) }

private fun caseSuperclassInitializationOrder(): String {
    classInitializationEvents.clear()
    InitializationChild()
    return classInitializationEvents.joinToString(",")
}

private val branchInitA = if (1 > 2) 1 else 2
private val branchInitB = if (1 < 2) 3 else 4
private val branchInitC = when {
    branchInitA > branchInitB -> 100
    branchInitA < branchInitB -> 200
    else -> 300
}
private var branchInitD = if (branchInitC == 200) branchInitA * branchInitB else 0

private fun caseTopLevelIfInitializersRuntime() {
    println(branchInitA)
    println(branchInitB)
    println(branchInitC)
    if (branchInitA < branchInitB) {
        branchInitD = branchInitD + 1
    } else {
        branchInitD = branchInitD - 1
    }
    println(branchInitD)
}

private val branchInitText = if (1 > 2) "gt" else "eq"
private val branchInitTextLength = branchInitText.length

private fun caseTopLevelStringPropertyReadRuntime() {
    println(branchInitText.length)
    println(branchInitText)
    println(branchInitTextLength)
}

private open class ObjectCtorBase(val v: Int)
private object ObjectCtorChild : ObjectCtorBase(7)
private fun caseNamedObjectSuperCtorArgs() = (ObjectCtorChild.v).toString()

private open class ObjectNoArgBase {
    val answer: Int = 42
    open fun describe(): String = "Fixed(" + answer + ")"
}
private object ObjectNoArgChild : ObjectNoArgBase()
private fun caseNamedObjectNoCtorArgs() {
    println(ObjectNoArgChild.answer)
    println(ObjectNoArgChild.describe())
}

private open class ObjectOverloadBase {
    val label: String
    constructor(v: Int) { label = "int:" + v }
    constructor(s: String) { label = "str:" + s }
}
private object ObjectFromInt : ObjectOverloadBase(7)
private object ObjectFromString : ObjectOverloadBase("hi")
private fun caseNamedObjectSuperCtorOverload() {
    println(ObjectFromInt.label)
    println(ObjectFromString.label)
}

private open class ObjectTopLevelBase(val s: Int)
private val objectCtorSeed = 40
private object ObjectTopLevelChild : ObjectTopLevelBase(objectCtorSeed + 2)
private fun caseNamedObjectTopLevelArg() = (ObjectTopLevelChild.s).toString()

private open class ObjectInitOrderBase(val step: Int)
private object ObjectInitOrderChild : ObjectInitOrderBase(3) {
    val own: Int = step * 10
}
private fun caseNamedObjectInitOrder() = (ObjectInitOrderChild.own).toString()

private open class ObjectOverrideBase { open fun describe(): String = "base" }
private object ObjectOverrideChild : ObjectOverrideBase() { override fun describe(): String = "named" }
private fun caseNamedObjectOverrideDispatch(): String {
    val b: ObjectOverrideBase = ObjectOverrideChild
    return b.describe()
}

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

private enum class EnumEntriesIndexMinimalReproDirection { NORTH, SOUTH }
private fun caseEnumEntriesIndexMinimalRepro() = (enumEntries<EnumEntriesIndexMinimalReproDirection>()[0]).toString()

private enum class EnumEntriesIndexReceiverShapesDirection { NORTH, SOUTH, EAST, WEST }

private fun caseEnumEntriesIndexReceiverShapes() {
    println(EnumEntriesIndexReceiverShapesDirection.entries[1])
    println(EnumEntriesIndexReceiverShapesDirection.entries.get(2))
    val entries: EnumEntries<EnumEntriesIndexReceiverShapesDirection> = EnumEntriesIndexReceiverShapesDirection.entries
    for (i in entries.indices) {
        println(entries[i])
    }
    println(entries[0] == EnumEntriesIndexReceiverShapesDirection.NORTH)
    println(enumValues<EnumEntriesIndexReceiverShapesDirection>()[2] == EnumEntriesIndexReceiverShapesDirection.entries[2])
}

private enum class EnumAnyWideningMinimalReproDirection { NORTH, SOUTH }
// KUU-3672: a class nested inside an enum entry's anonymous class body never
// got delegation storage (`$delegate_I` field / forwarders), so
// `inner class Inner : IFoo by FOO` produced an uninitialized itable slot and
// `z.foo()` fell through to null. Separately, an enum entry used as a `by`
// delegate expression (even from a top-level class, `D : IFoo by Test.BAR`)
// stored the raw ordinal into the object field — ordinal 0 is a null handle —
// instead of the tagged enum box. JetBrains
// enum/enumEntryReferenceFromInnerClassConstructor3.kt + sibling variants.

interface IFoo {
    fun foo(): String
}

interface IBar {
    fun bar(): String
}

enum class Test : IFoo, IBar {
    FOO {
        // FOO referenced from inner class constructor with initialized 'this',
        // in delegate initializer.
        inner class Inner : IFoo by FOO

        val z = Inner()

        override fun foo() = "OK"

        override fun bar() = z.foo()
    },
    ;
}

enum class Other : IFoo {
    A { override fun foo() = "A-OK" },
    B { override fun foo() = "B-OK" },
    ;
}

// The same raw-ordinal store broke delegation to an enum entry from an
// ordinary class field too.
class Delegator : IFoo by Other.B

// ... and from another enum's class-level delegation (per-entry side slot).
enum class Deleg : IFoo by Other.A { X, Y }

private fun caseEnumEntryInnerClassDelegation() {
    println(Test.FOO.bar())
    println(Test.FOO.foo())
    println(Delegator().foo())
    println(Deleg.X.foo())
    println(Deleg.Y.foo())
}

private fun caseEnumAnyWideningMinimalRepro() {
    val x: Any = EnumAnyWideningMinimalReproDirection.NORTH
    println(x)
    println(listOf(EnumAnyWideningMinimalReproDirection.NORTH, EnumAnyWideningMinimalReproDirection.SOUTH))
}

private enum class EnumAnyWideningIsAsDirection { NORTH, SOUTH, EAST, WEST }

private fun caseEnumAnyWideningIsAs() {
    val boxed: Any = EnumAnyWideningIsAsDirection.WEST
    println(boxed is EnumAnyWideningIsAsDirection)
    val unboxed = boxed as EnumAnyWideningIsAsDirection
    println(unboxed)
    val safe = boxed as? EnumAnyWideningIsAsDirection
    if (safe != null) println(safe) else println("null")
    println(EnumAnyWideningIsAsDirection::class.isInstance(boxed))
    println(EnumAnyWideningIsAsDirection::class.isInstance("not an enum"))
    val wrong: Any = 42
    val wrongSafe = wrong as? EnumAnyWideningIsAsDirection
    if (wrongSafe != null) println(wrongSafe) else println("null")
}

private enum class EnumEntryBodyImplicitNameE {
    A {
        override fun describe(): String = "base-" + name
    };
    abstract fun describe(): String
}

private fun caseEnumEntryBodyImplicitName() = EnumEntryBodyImplicitNameE.A.describe()

private enum class EnumCollectionHOFConstructorPropertyColor(val rgb: Int) {
    RED(0xFF0000),
    GREEN(0x00FF00),
    BLUE(0x0000FF),
}

private fun caseEnumCollectionHOFConstructorProperty() {
    println(EnumCollectionHOFConstructorPropertyColor.entries.find { it.rgb == 0xFF0000 })
    println(EnumCollectionHOFConstructorPropertyColor.values().find { it.rgb == 0x00FF00 })
    println(EnumCollectionHOFConstructorPropertyColor.entries.find { it.rgb == 123456 })
}

private enum class EnumEntriesIndexedAccessDirection { NORTH, SOUTH, EAST, WEST }

private fun caseEnumEntriesIndexedAccess() {
    println(EnumEntriesIndexedAccessDirection.entries[0])
    println(EnumEntriesIndexedAccessDirection.entries[3])
    println(enumEntries<EnumEntriesIndexedAccessDirection>()[1])
    println(EnumEntriesIndexedAccessDirection.entries[0] == EnumEntriesIndexedAccessDirection.NORTH)
    println(EnumEntriesIndexedAccessDirection.entries[1] == EnumEntriesIndexedAccessDirection.SOUTH)
    println(EnumEntriesIndexedAccessDirection.entries[0] == EnumEntriesIndexedAccessDirection.SOUTH)
    println(enumValues<EnumEntriesIndexedAccessDirection>()[2] == EnumEntriesIndexedAccessDirection.EAST)
}

private enum class FullyQualifiedEnumValuesAndEntriesColor { RED, GREEN, BLUE }
private fun caseFullyQualifiedEnumValuesAndEntries() {
    println(kotlin.enumValues<FullyQualifiedEnumValuesAndEntriesColor>().size)
    println(kotlin.enums.enumEntries<FullyQualifiedEnumValuesAndEntriesColor>().size)
}

private enum class EnumValuesForInConstructorPropertyDogs(val id: String) {
    BULLDOG("bulldog"), TERRIER("terrier"), HOUND("hound"), MASTIFF("mastiff")
}

private fun caseEnumValuesForInConstructorProperty() {
    for (value in EnumValuesForInConstructorPropertyDogs.values())
        println("${value.name} -> ${value.id}")
}

private enum class Choice { FIRST, SECOND }
private fun number(x: Int?): Int = x ?: 42
private fun ordinal(x: Choice?): Int = (x ?: Choice.SECOND).ordinal
private fun encoding(x: Charset?): String = (x ?: Charsets.UTF_16).name()
private fun text(x: String?): String = x ?: "fallback"

private fun caseNativeNullableZero() {
    println(number(0))
    println(number(null))
    println(ordinal(Choice.FIRST))
    println(ordinal(null))
    println(encoding(Charsets.UTF_8))
    println(encoding(null))
    println(text(null))
}

private open class SecondaryDelegatingDefaultBase(val args: String) {
    constructor(arg: Any = 1) : this(arg.toString())
}

private object SecondaryDelegatingDefaultObject : SecondaryDelegatingDefaultBase() {}

private fun caseSecondaryConstructorDefaultInObjectSuperCall(): String =
    object : SecondaryDelegatingDefaultBase() {}.args

private fun caseFixtureBasicHello() {
    println("hello")
}

private var packageStoreCount = 0
private var packageStoreEffects = 0
private fun packageStoreSeed(): Int { packageStoreEffects += 1; return 4 }
private var packageStoreInitialized = packageStoreSeed()
private var packageStoreNullable: Int? = null
private var packageStoreBacking = 0
private var packageStoreAccessor: Int
    get() = packageStoreBacking + 1
    set(value) { packageStoreEffects += 1; packageStoreBacking = value + 2 }
private fun packageStoreAdd(amount: Int): Int { packageStoreCount += amount; return packageStoreCount }

private fun casePackagePropertyStores(): String {
    val first = packageStoreAdd(2)
    var packageStoreCount = 3
    packageStoreCount += 4
    val second = packageStoreAdd(packageStoreCount)
    packageStoreInitialized += 2
    packageStoreNullable = 8
    val value = packageStoreNullable ?: -1
    packageStoreNullable = null
    packageStoreAccessor = 3
    val readAccessor = packageStoreAccessor
    return "$first,$second,$packageStoreCount,$packageStoreInitialized,$value,$readAccessor,${packageStoreNullable == null},$packageStoreEffects"
}

fun main() {
    caseNestedSingletonScope()
    println("[basic_hello]")
    caseFixtureBasicHello()
    println("[package_property_stores] ${casePackagePropertyStores()}")
    println("[secondary_constructor_default_object_super_call] " + caseSecondaryConstructorDefaultInObjectSuperCall())
    println("[super_constructor_closure_capture1]")
    caseSuperConstructorClosureCapture1()
    println("[super_constructor_closure_capture2]")
    caseSuperConstructorClosureCapture2()
    println("[subclass_inherited_initializers]")
    caseSubclassInheritedInitializers()
    println("[secondary_constructor_body_initializers]")
    caseSecondaryConstructorBodyInitializers()
    println("[constructor_delegation_sibling_overload]")
    caseConstructorDelegationSiblingOverload()
    println("[nested_super_constructor_object_receiver]")
    caseNestedSuperConstructorObjectReceiver()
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
    println("[top_level_if_initializers_runtime]")
    caseTopLevelIfInitializersRuntime()
    println("[top_level_string_property_read_runtime]")
    caseTopLevelStringPropertyReadRuntime()
    println("[named_object_super_ctor_args] ${caseNamedObjectSuperCtorArgs()}")
    println("[named_object_no_ctor_args]")
    caseNamedObjectNoCtorArgs()
    println("[named_object_super_ctor_overload]")
    caseNamedObjectSuperCtorOverload()
    println("[named_object_top_level_arg] ${caseNamedObjectTopLevelArg()}")
    println("[named_object_init_order] ${caseNamedObjectInitOrder()}")
    println("[named_object_override_dispatch] ${caseNamedObjectOverrideDispatch()}")
    println("[secondary_constructor_custom_getter_backing_field]")
    caseSecondaryConstructorCustomGetterBackingField()
    println("[nested_object_super_ctor_args]")
    caseNestedObjectSuperCtorArgs()
    println("[nested_object_iface_super_ctor]")
    caseNestedObjectIfaceSuperCtor()
    println("[nested_object_first_member_access]")
    caseNestedObjectFirstMemberAccess()
    println("[enum_value_of_and_values]")
    caseEnumValueOfAndValues()
    println("[user_array_list_constructor]")
    caseUserArrayListConstructor()
    println("[enum_entries_index_minimal_repro] ${caseEnumEntriesIndexMinimalRepro()}")
    println("[enum_entries_index_receiver_shapes]")
    caseEnumEntriesIndexReceiverShapes()
    println("[enum_any_widening_minimal_repro]")
    caseEnumAnyWideningMinimalRepro()
    println("[enum_entry_inner_class_delegation]")
    caseEnumEntryInnerClassDelegation()
    println("[enum_any_widening_is_as]")
    caseEnumAnyWideningIsAs()
    println("[enum_entry_body_implicit_name] ${caseEnumEntryBodyImplicitName()}")
    println("[enum_collection_hofconstructor_property]")
    caseEnumCollectionHOFConstructorProperty()
    println("[enum_entries_indexed_access]")
    caseEnumEntriesIndexedAccess()
    println("[fully_qualified_enum_values_and_entries]")
    caseFullyQualifiedEnumValuesAndEntries()
    println("[enum_values_for_in_constructor_property]")
    caseEnumValuesForInConstructorProperty()
    println("[native_nullable_zero]")
    caseNativeNullableZero()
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
