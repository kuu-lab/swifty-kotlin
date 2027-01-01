data class UnitHolder(val value: Unit)
data class NullableUnitHolder(val value: Unit?)
fun main() {
    val unit = UnitHolder(Unit)
    println(unit.toString())
    println(unit)
    println(unit.component1())

    println(NullableUnitHolder(Unit))
    println(NullableUnitHolder(null))
}
