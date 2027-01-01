// DIFF_EXPECT_STDERR_EMPTY
import java.util.LinkedList

class V(val x: Int) {
    override fun toString(): String = "V$x"
}

data class D(val x: Int)

data class W(val l: List<D>, val v: V)

private fun caseCollectionRenderingCallsElementOverrides() {
    println(V(1))
    println(D(1))
    println(listOf(V(1), V(2)))
    println(listOf(D(1), D(2)))
    println(setOf(V(1)))
    println(mapOf("k" to V(1)))
    println(mapOf(V(1) to "k"))
    println(listOf(listOf(V(1))))
    println("${listOf(V(1))}")
    println(listOf(V(1)).joinToString())
    println(W(listOf(D(1)), V(2)))
    println(Pair(V(1), D(2)))
    println(listOf(Pair(V(1), 2)))
}

private fun caseMigratedIterableJoinToAppendsToStringBuilder() {
    val values: Collection<Int> = listOf(1, 2, 3)
    val first = StringBuilder("seed:")
    values.joinTo(first, "|", "<", ">")
    println(first.toString())

    val second = StringBuilder()
    listOf("a", "b", "c").joinTo(second)
    println(second.toString())

    val third = StringBuilder()
    setOf("x", "y").joinTo(third, ";", "[", "]")
    println(third.toString())
}

private fun caseSequenceJoinIntoStringBuilder() {
    val first = StringBuilder("seed:")
    sequenceOf(1, 2, 3).joinTo(first, "|", "<", ">")
    println(first.toString())

    val second = StringBuilder()
    sequenceOf("a", "b", "c").joinTo(second)
    println(second.toString())
}

private fun case_list_array_join_ksp620() {
    val list: List<Int?> = listOf(1, null, 3)
    val array: Array<Int?> = arrayOf(1, null, 3)

    println(list.joinToString("|", "<", ">", 2, "..."))
    println(array.joinToString("|", "<", ">", 2, "..."))
    println(list.joinToString("|", "<", ">", 2, "...") { it.toString() })
    println(array.joinToString("|", "<", ">", 2, "...") { it.toString() })

    val listBuffer = StringBuilder()
    list.joinTo(listBuffer, "|", "<", ">", 2, "...")
    println(listBuffer)

    val arrayBuffer = StringBuilder()
    array.joinTo(arrayBuffer, "|", "<", ">", 2, "...") { it.toString() }
    println(arrayBuffer)

    println(emptyList<Int>().joinToString("|", "<", ">", 2, "..."))
    println(emptyArray<Int>().joinToString("|", "<", ">", 2, "..."))
}

private fun caseCodegenIterableJoinToStringUsesRuntimeDefaultsAndNamedArguments() {
    val collection: Collection<Int> = listOf(1, 2, 3)
    println(collection.joinToString())
    println(collection.joinToString(" | "))
    println(collection.joinToString(prefix = "<", postfix = ">"))
    println(collection.joinToString(separator = ":", prefix = "[", postfix = "]"))

    val set: Set<String> = setOf("x", "y")
    println(set.joinToString(";"))

    val parts = "a\r\nbb\r\nccc".split("\r\n")
    println(parts.joinToString(",") { it.length.toString() })

    val list = listOf("a", "bb", "ccc")
    println(list.joinToString { it.length.toString() })
    println(list.joinToString(",", "[", "]") { it.length.toString() })

    val empty = emptyList<String>()
    println(empty.joinToString { it.length.toString() })

    val iter: Iterable<String> = listOf("a", "bb", "ccc")
    println(iter.joinToString("-") { "<" + it + ">" })

    val descendingChars = 'f' downTo 'a' step 2
    println(('e' downTo 'a').joinToString(""))
    println(descendingChars.joinToString(prefix = "[", postfix = "]"))
    println(descendingChars.joinToString("|") { it.toString() })

    // Named-argument calls without a transform must keep resolving to
    // the plain (separator, prefix, postfix) overload.
    println(list.joinToString(prefix = "<", postfix = ">"))

    val nullable: List<String>? = listOf("one", "two")
    println(nullable?.joinToString(","))
    println(nullable?.joinToString(prefix = "<", postfix = ">"))
    println(nullable?.joinToString(limit = 1))
    println(nullable?.joinToString(truncated = "more", limit = 1))
    println(nullable?.joinToString(":", postfix = "}", limit = 1, prefix = "{"))
    val absent: List<String>? = null
    println(absent?.joinToString(limit = 1))

    try {
        println(listOf(1, 2, 3).joinToString(",") {
            if (it == 2) throw IllegalStateException("boom")
            it.toString()
        })
        println("missing-throw")
    } catch (e: IllegalStateException) {
        println("caught: " + e.message)
    }
}

class LLVMMapEntry(override val key: String, override val value: Int) : Map.Entry<String, Int>

class LLVMMapInput : AbstractMap<String, Int>() {
    override val entries: Set<Map.Entry<String, Int>> get() = setOf(LLVMMapEntry("source", 9))
}

class LLVMMapTarget : AbstractMutableMap<String, Int>() {
    private val backing = mutableMapOf("initial" to 1)
    override val entries: MutableSet<MutableMap.MutableEntry<String, Int>> get() = backing.entries
    override fun put(key: String, value: Int): Int? = backing.put(key, value)
}

fun llvmExerciseMap(target: MutableMap<String, Int>) {
    target.put("new", 4)
    val input: Map<String, Int> = LLVMMapInput()
    target.putAll(input)
    println(target["source"])
}

private fun caseLLVMInheritedMapToString() {
    val target = LLVMMapTarget()
    llvmExerciseMap(target)
    println(target.toString())
    val erased: Any = target
    println(erased)
    println(LLVMMapInput().toString())
}

private class EqualToAnything {
    override fun equals(other: Any?): Boolean = true
    override fun hashCode(): Int = 0
    override fun toString(): String = "other"
}

private fun caseLinkedListSelfString() {
    val list = LinkedList<Any?>()
    println(list)
    list.add(null)
    list.add("tail")
    list.add(list)
    println(list)
    println(list.toString())
    val erased: Any = list
    println(erased)
    val child = LinkedList<Any?>()
    child.add("value")
    val parent = LinkedList<Any?>()
    parent.add(child)
    parent.add(EqualToAnything())
    parent.add(parent)
    println(parent)
}

private fun caseCodegenHashSetOfFactoryUsesMutableRuntimeSet() {
    val set = hashSetOf(1, 2, 2)
    println(set)
    println(set.add(3))
    println(set)

    val empty = hashSetOf<String>()
    empty.add("x")
    println(empty)
}

private fun caseCodegenListToHashSetDeduplicatesAndReturnsMutableSet() {
    val sourceList = listOf(1, 2, 2, 3)
    val hashSet = sourceList.toHashSet()
    println(hashSet)
    println(hashSet.contains(2))
    hashSet.add(4)
    println(sourceList.contains(4))
    println(hashSet)
}

fun main() {
    println("[collection_rendering_calls_element_overrides]")
    caseCollectionRenderingCallsElementOverrides()
    println("[list_array_join_ksp620]")
    case_list_array_join_ksp620()
    println("[migrated_iterable_join_to_appends_to_string_builder]")
    caseMigratedIterableJoinToAppendsToStringBuilder()
    println("[SequenceJoinIntoStringBuilder]")
    caseSequenceJoinIntoStringBuilder()
    println("[codegen_iterable_join_to_string_uses_runtime_defaults_and_named_arguments]")
    caseCodegenIterableJoinToStringUsesRuntimeDefaultsAndNamedArguments()
    println("[llvm_inherited_map_to_string]")
    caseLLVMInheritedMapToString()
    println("[linked_list_self_string]")
    caseLinkedListSelfString()
    println("[hash_set_factory_mutation]")
    caseCodegenHashSetOfFactoryUsesMutableRuntimeSet()
    println("[list_to_hash_set_copy]")
    caseCodegenListToHashSetDeduplicatesAndReturnsMutableSet()
}
