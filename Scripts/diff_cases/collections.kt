fun caseBuilderMutation(): String {
    val values = buildList {
        add(3)
        addAll(listOf(1, 2))
    }
    val changed = values.filter { it > 1 }.toMutableList()
    changed += 4
    return changed.joinToString(",")
}

fun caseGenericCollectionHof(): String {
    val grouped = listOf("a1", "b2", "a3", "b4").groupBy { it.first() }
    return grouped.mapValues { (_, values) -> values.map { it.last().digitToInt() }.sum() }
        .toSortedMap()
        .entries
        .joinToString(",") { "${it.key}:${it.value}" }
}

private class Version(val major: Int, val minor: Int) : Comparable<Version> {
    override fun compareTo(other: Version): Int {
        val majorOrder = major.compareTo(other.major)
        return if (majorOrder != 0) majorOrder else minor.compareTo(other.minor)
    }
}

fun caseUserComparableSorting(): String = listOf(
    Version(1, 5), Version(1, 2), Version(0, 9),
).sorted().joinToString(",") { "${it.major}.${it.minor}" }

fun main() {
    println("[builder_mutation] ${caseBuilderMutation()}")
    println("[generic_collection_hof] ${caseGenericCollectionHof()}")
    println("[user_comparable_sorting] ${caseUserComparableSorting()}")
}
