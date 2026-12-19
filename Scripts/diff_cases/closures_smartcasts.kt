private class ClosureSubject(val name: String)

fun caseSmartCastCapture(): String {
    val subject: Any? = ClosureSubject("capture")
    return if (subject is ClosureSubject) {
        val readName = { subject.name }
        "${readName()}|${readName().length}"
    } else {
        "missing"
    }
}

fun caseMutableClosureCapture(): String {
    var count = 1
    val add: (Int) -> Int = { amount ->
        count += amount
        count
    }
    val first = add(2)
    val second = add(3)
    return "$first|$second|$count"
}

// Preserves source regression unbraced_if_assignments.kt.
private fun choose(flag: Boolean): Int {
    var value = 0
    if (flag) value = 1 else value = 2
    return value
}

private fun nested(outer: Boolean, inner: Boolean): Int {
    var value = 0
    if (outer) value = if (inner) 10 else 20 else value = 30
    return value
}

private fun dangling(outer: Boolean, inner: Boolean): Int {
    var value = 0
    if (outer) if (inner) value = 1 else value = 2 else value = 3
    return value
}

private fun comparison(flag: Boolean, input: Int): Boolean {
    var value = false
    if (flag) value = input < 0 else value = true
    return value
}

private fun template(outer: Boolean, input: Int): String {
    var value = ""
    if (outer) value = "${if (input > 0) 1 else 2}" else value = "outer"
    return value
}

fun case_codegen_unbraced_if_assignments() {
    println(choose(true))
    println(choose(false))
    println(nested(true, true))
    println(nested(true, false))
    println(nested(false, true))
    println(dangling(true, true))
    println(dangling(true, false))
    println(dangling(false, true))
    var total = 0
    for (index in 0..3) {
        if (index % 2 == 0) total += 1 else total += 10
    }
    println(total)
    println(comparison(true, -1))
    println(comparison(true, 1))
    println(comparison(false, -1))
    println(comparison(false, 1))
    println(template(true, 1))
    println(template(true, -1))
    println(template(false, 1))
}

// Preserves source regression kuu_1867_uninitialized_val_if_else.kt.
enum class Event { START, TEXT, CDATA, END }

private fun event(cdata: Boolean): Event {
    val result: Event
    if (cdata) result = Event.CDATA else result = Event.TEXT
    return result
}

private fun integerValue(flag: Boolean): Int {
    val result: Int
    if (flag) result = 42 else result = 17
    return result
}

private fun referenceValue(flag: Boolean): String {
    val result: String
    if (flag) result = "alpha" else result = "beta"
    return result
}

fun case_codegen_kuu_1867_uninitialized_val_if_else() {
    println(event(true))
    println(event(false))
    println(integerValue(true))
    println(integerValue(false))
    println(referenceValue(true))
    println(referenceValue(false))
}

// Preserves source regression mutable_capture_conditional_initialization.kt.
private inline fun visit(action: () -> Unit) = action()

private fun CodegenMutableCaptureConditionalInitializationchoose(first: Boolean): String {
    var value = ""
    if (first) visit { value += "a" } else visit { value += "b" }
    return value
}

private fun select(mode: Int): Int {
    var value = 10
    when (mode) {
        0 -> visit { value += 1 }
        1 -> visit { value += 2 }
        else -> visit { value += 3 }
    }
    return value
}

fun case_codegen_mutable_capture_conditional_initialization() {
    println(CodegenMutableCaptureConditionalInitializationchoose(true))
    println(CodegenMutableCaptureConditionalInitializationchoose(false))
    println(CodegenMutableCaptureConditionalInitializationchoose(false))
    println(CodegenMutableCaptureConditionalInitializationchoose(true))
    println(select(0))
    println(select(1))
    println(select(2))
    println(select(1))
}

// Preserves source regression kuu1853_nullable_string_assignment.kt.
fun case_codegen_kuu1853_nullable_string_assignment() {
    var s: String? = null
    s = if (true) "x" else "y"
    println(s)

    var s2: String? = null
    s2 = "direct"
    println(s2)

    var number: Int? = null
    number = 1
    println(number)

    var flag: Boolean? = null
    flag = true
    println(flag)

    var initialized: String? = "initial"
    initialized = "updated"
    println(initialized)
}

private abstract class Kuu3183ClosureBase(val fn: () -> String)

private class Kuu3183ClosureOuter {
    val ok = "OK"
    inner class Inner : Kuu3183ClosureBase(::ok)
}

fun caseKuu3183BoundReference() {
    println(Kuu3183ClosureOuter().Inner().fn())
}

private class Kuu3183CapturedStyle {
    data class Style(
        val color: Int? = null,
        val underlined: Boolean? = null,
        val separator: String = ""
    )

    init {
        var flag: Boolean? = null
        val receiver: String = "123"
        try {
            receiver.let {
                flag = false
            }
        } finally {
            receiver.hashCode()
        }
        val style = Style(null, flag, "123")
    }
}

private fun kuu3183CapturedStyleBox(): String {
    Kuu3183CapturedStyle()
    return "OK"
}

fun caseKuu3183CapturedVarFinally() {
    println(kuu3183CapturedStyleBox())
}

private var kuu3183CapturedSetResult = "fail"

fun <T, R> kuu3183MyWith(receiver: T, block: T.() -> R): R = receiver.block()

private object Kuu3183CapturedSetReceiver {
    operator fun Any?.get(key: String) = "OK"
    operator fun Any?.set(key: String, value: String) {
        kuu3183CapturedSetResult = value
    }
}

private object Kuu3183CapturedSet {
    fun bar() = kuu3183MyWith(Kuu3183CapturedSetReceiver) {
        val x = object {
            init {
                38["Hello!"] = "OK"
            }
        }
        kuu3183CapturedSetResult
    }
}

private fun kuu3183CapturedSetBox(): String = Kuu3183CapturedSet.bar()

fun caseKuu3183ObjectInitExtensionSet() {
    println(kuu3183CapturedSetBox())
}

private fun caseAnyTypedLocalVarReassignment() {
    var i: Any = 42
    i = 99L
    println(i is Long)
    println(i is Int)
    println(i)
}

private fun caseAnyTypedLocalValWithoutReassignment() {
    val i: Any = 42
    println(i is Int)
    println(i is Long)
}

private fun caseAnyTypedLocalVarMultipleReassignments() {
    var a: Any = "hello"
    println(a is String)
    a = 42
    println(a is Int)
    println(a is String)
    a = 3.14
    println(a is Double)
    println(a is Int)
}

private fun caseAnyTypedLocalVarWithoutInitializer() {
    var i: Any
    i = 42
    println(i is Int)
    println(i is Long)
}

private fun caseNumberTypedLocalVarReassignment() {
    var n: Number = 42
    println(n is Int)
    println(n is Long)
    n = 99L
    println(n is Long)
    println(n is Int)
    println(n)
}

fun main() {
    println("[unbraced_if_assignments]")
    case_codegen_unbraced_if_assignments()
    println("[kuu_1867_uninitialized_val_if_else]")
    case_codegen_kuu_1867_uninitialized_val_if_else()
    println("[mutable_capture_conditional_initialization]")
    case_codegen_mutable_capture_conditional_initialization()
    println("[kuu1853_nullable_string_assignment]")
    case_codegen_kuu1853_nullable_string_assignment()
    println("[smartcast_capture] ${caseSmartCastCapture()}")
    println("[mutable_capture] ${caseMutableClosureCapture()}")
    println("[kuu_3183_bound_reference]")
    caseKuu3183BoundReference()
    println("[kuu_3183_captured_var_finally]")
    caseKuu3183CapturedVarFinally()
    println("[kuu_3183_object_init_extension_set]")
    caseKuu3183ObjectInitExtensionSet()
    println("[any_typed_local_var_reassignment]")
    caseAnyTypedLocalVarReassignment()
    println("[any_typed_local_val_without_reassignment]")
    caseAnyTypedLocalValWithoutReassignment()
    println("[any_typed_local_var_multiple_reassignments]")
    caseAnyTypedLocalVarMultipleReassignments()
    println("[any_typed_local_var_without_initializer]")
    caseAnyTypedLocalVarWithoutInitializer()
    println("[number_typed_local_var_reassignment]")
    caseNumberTypedLocalVarReassignment()
}
