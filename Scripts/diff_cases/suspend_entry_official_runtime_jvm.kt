// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM official-runtime suspend main class launcher.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.text.endsWith as ew
import kotlin.text.toInt as asInt
import kotlin.text.trim as tr

@JvmInline value class V(val value: Int)
@JvmInline value class Wide(val value: Long)
interface Source { suspend fun get(v: V): V }
open class Base: Source { override suspend fun get(v: V): V = V(v.value + 1) }
class Child: Base() { override suspend fun get(v: V): V { val x = super.get(v); return V(x.value + 1) } }
suspend fun echo(v: V = V(21)): V = v
suspend fun optional(v: V? = null): V? = v
suspend fun V.plus(other: V = V(1)): V = V(value + other.value)
suspend fun wide(v: Wide): Wide = v
suspend fun number(v: Int): Int = v
private suspend fun caseM14SuspendValueClassesDefaultsAndDispatch() {
    println(echo()); println(optional()); println(optional(V(7))); println(V(20).plus())
    val source: Source = Child(); println(source.get(V(40)))
    val callback: suspend () -> V = { echo(V(42)) }; println(callback())
    println(wide(Wide(9L)))
    val ref: suspend (V) -> V = ::echo; println(ref(V(9)))
    val plain: suspend (Int) -> Int = ::number; println(plain(10))
    println(V(number(11)))
}

@JvmInline value class Text(val value: String)
interface Echo { suspend fun echo(v: Text): Text }
class Normal: Echo { override suspend fun echo(v: Text): Text = v }
@JvmInline value class Own(val value: Long): Echo {
    override suspend fun echo(v: Text): Text = v
    suspend fun get(v: Text = Text("member")): Text = v
}
inline fun save(v: Text, noinline block: (Text) -> Text): () -> Text = { block(v) }
inline fun cross(v: Text, crossinline block: (Text) -> Text): () -> Text = { block(v) }
private suspend fun caseM14SuspendReferenceInterfacesAndValueMembers() {
    val normal: Echo = Normal(); val own: Echo = Own(9L)
    println(normal.echo(Text("normal"))); println(own.echo(Text("own")))
    println(Own(7L).get()); println(save(Text("saved")) { it }()); println(cross(Text("cross")) { it }())
}


private suspend fun caseTextOperationsResolveThroughAliasedImportsAndCallableReferences() {
    println("abc".ew("c"))
    println("abc".ew("C", ignoreCase = true))
    println("ff".asInt(16))
    println("xxaxx".tr('x'))
    val nullable: String? = "abc"
    println(nullable?.ew("c"))
    println(with("hello") { ew("lo") })
    val boundDefault: (String) -> Boolean = "abc"::ew
    println(boundDefault("bc"))
    val unboundDefault: (String, String) -> Boolean = String::ew
    println(unboundDefault("abc", "b"))
    val sequence: (CharSequence, CharSequence) -> Boolean = CharSequence::ew
    println(sequence(StringBuilder("xyz"), "yz"))
    val upper: (String) -> String = String::uppercase
    println(upper("abc"))
    val notBlank: () -> Boolean = "hello"::isNotBlank
    println(notBlank())
    val trimChars: (String, CharArray) -> String = String::tr
    println(trimChars("--a--", charArrayOf('-')))
    val parse: (String) -> Int = String::asInt
    println(parse("42") + 1)
    val discard: (String) -> Unit = String::uppercase
    discard("x")
    println(listOf("x", "").map(String::isNotEmpty))
    println(String::trimIndent.name)
    val contains: (CharSequence, CharSequence) -> Boolean = CharSequence::contains
    println(contains("abc", "b"))
    val containsChar: (CharSequence, Char) -> Boolean = CharSequence::contains
    println(containsChar("abc", 'z'))
    val suspended: suspend (String) -> String = String::trimIndent
    println(suspended("   y"))
    println((String::trimIndent as (String) -> String) == Holder().indent())
    val same: (CharSequence, CharSequence?) -> Boolean = CharSequence::contentEquals
    println(same("a", null))
    println(same(StringBuilder("ab"), "ab"))
    val sameCase: (CharSequence, CharSequence?, Boolean) -> Boolean = CharSequence::contentEquals
    println(sameCase("AB", "ab", true))
    val nothing: String? = null
    val boundNull: (CharSequence?) -> Boolean = nothing::contentEquals
    println(boundNull(null))
    println(boundNull("a"))
    val strip: (String, Char, Char) -> String = String::tr
    println(strip("-+a+-", '-', '+'))
    val strip2: (String, Char, Char) -> String = String::tr
    println(strip == strip2)
    val splitTwo: (String, String, String) -> List<String> = String::split
    println(splitTwo("a,b;c", ",", ";"))
}

class Holder { fun indent(): (String) -> String = String::trimIndent }

suspend fun main() {
    println("[m14_suspend_value_classes_defaults_and_dispatch]")
    caseM14SuspendValueClassesDefaultsAndDispatch()
    println("[m14_suspend_reference_interfaces_and_value_members]")
    caseM14SuspendReferenceInterfacesAndValueMembers()
    println("[text_operations_resolve_through_aliased_imports_and_callable_references]")
    caseTextOperationsResolveThroughAliasedImportsAndCallableReferences()
}
