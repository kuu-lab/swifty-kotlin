// DIFF_JVM
// DIFF_SKIP_NATIVE: JVM class-only launch; exercise the default-imported ArrayList without explicit imports.
// DIFF_JVM_RUNTIME_PARITY: standalone-class

class DispatchingArrayList : ArrayList<Int>() {
    override fun add(element: Int): Boolean {
        println("override")
        return super.add(element)
    }
}

private fun case_arraylist_virtual_override_dispatch() {
    val list: ArrayList<Int> = DispatchingArrayList()
    println(list.add(1))
}

class InheritedStringArrayList : ArrayList<String>()

private fun case_arraylist_inherited_indexed_access() {
    val a = InheritedStringArrayList()
    println(a.add("x"))
    println(a.size)
    println(a[0])
    a[0] = "y"
    println(a[0])
}

class InheritedIntArrayList : ArrayList<Int>()

private fun case_arraylist_compound_indexed_assignment() {
    val a = InheritedIntArrayList()
    a.add(1)
    a[0] += 1
    println(a[0])
}

open class IntermediateArrayList : ArrayList<Int>()
class IndirectSuperArrayList : IntermediateArrayList() {
    override fun add(element: Int): Boolean {
        return super.add(element)
    }
    override fun get(index: Int): Int = super[index]
    override fun set(index: Int, element: Int): Int {
        super[index] = element
        return element
    }
}

private fun case_arraylist_indirect_super_dispatch() {
    val xs: ArrayList<Int> = IndirectSuperArrayList()
    println(xs.add(1))
    println(xs[0])
    xs[0] = 2
    println(xs[0])
}

class DirectSuperArrayList : ArrayList<String>() {
    override fun get(index: Int): String = super[index]
    override fun set(index: Int, element: String): String {
        super[index] = element
        return element
    }
}

private fun case_arraylist_direct_super_dispatch() {
    val xs: ArrayList<String> = DirectSuperArrayList()
    xs.add("x")
    println(xs[0])
    xs[0] = "y"
    println(xs[0])
}

fun main() {
    println("[arraylist_virtual_override_dispatch]")
    case_arraylist_virtual_override_dispatch()
    println("[arraylist_inherited_indexed_access]")
    case_arraylist_inherited_indexed_access()
    println("[arraylist_compound_indexed_assignment]")
    case_arraylist_compound_indexed_assignment()
    println("[arraylist_indirect_super_dispatch]")
    case_arraylist_indirect_super_dispatch()
    println("[arraylist_direct_super_dispatch]")
    case_arraylist_direct_super_dispatch()
}
