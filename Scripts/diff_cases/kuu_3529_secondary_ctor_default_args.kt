// KSWIFTK_EXECUTION_TEST: module=SecondaryConstructorDefaultsAndSuperArguments surfaces=artifact opt=O0 stderr=any
// DIFF_JVM
// KUU-3529: overloaded secondary constructors whose call sites rely on
// default arguments must delegate to the resolved overload; default-argument
// stubs and `this(...)`/`super(...)` delegation combined used to produce
// invalid code.
//
// Oracle: JetBrains/Kotlin compiler/testData/codegen/box/secondaryConstructors/clashingDefaultConstructors.kt
open class A(val x: String = "abc", val y: String = "efg") {
    constructor(x: String, y: String, z: Int): this(x, y + "#" + z.toString())

    override fun toString() = "$x#$y"
}

class B : A {
    constructor(x: String, y: String, z: Int): super(x, y + z.toString())
    constructor(x: String = "xyz", y: String = "123") : super(x, y)
    constructor(x: Double): super(x.toString())
}

fun box(): String {
    val a1 = A().toString()
    if (a1 != "abc#efg") return "fail1: $a1"

    val a2 = A("hij", "klm", 1).toString()
    if (a2 != "hij#klm#1") return "fail2: $a2"

    val a3 = A(x="xyz").toString()
    if (a3 != "xyz#efg") return "fail3: $a3"

    val b1 = B().toString()
    if (b1 != "xyz#123") return "fail4: $b1"

    val b2 = B("hij", "klm", 2).toString()
    if (b2 != "hij#klm2") return "fail5: $b2"

    val b3 = B(123.1).toString()
    if (b3 != "123.1#efg") return "fail6: $b3"

    val b4 = B(x="test").toString()
    if (b4 != "test#123") return "fail7: $b4"
    return "OK"
}

fun main() {
    println(A().toString())
    println(A("hij", "klm", 1).toString())
    println(A(x="xyz").toString())
    println(B().toString())
    println(B("hij", "klm", 2).toString())
    println(B(123.1).toString())
    println(B(x="test").toString())
    println(box())
}
