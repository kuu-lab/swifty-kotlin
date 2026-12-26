private class Box(val values: IntArray) : Cloneable {
    public override fun clone(): Box = super.clone() as Box
}
fun main() {
    val original = Box(intArrayOf(42))
    val copy = original.clone()
    println(copy.values[0])
    println(copy !== original)
    println(copy.values === original.values)
    val array = intArrayOf(1, 2)
    val cloned: IntArray = array.clone()
    cloned[0] = 77
    println(array.toList())
    println(cloned.toList())
    val marker: Any = array
    println(marker is Cloneable)
}
