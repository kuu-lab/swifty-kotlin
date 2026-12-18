import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func collectionCopyConstructorDelegationPopulatesSubclass(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            class CopyList<E>(initial: Collection<E>) : ArrayList<E>(initial)
            class CopyLinkedSet<E>(initial: Collection<E>) : LinkedHashSet<E>(initial)
            class CopyTreeSet<E : Comparable<E>>(initial: Collection<E>) : java.util.TreeSet<E>(initial)
            class CopyHashMap<K, V>(initial: Map<K, V>) : HashMap<K, V>(initial)
            class CopyLinkedMap<K, V>(initial: Map<K, V>) : LinkedHashMap<K, V>(initial)

            fun main() {
                val list = CopyList(listOf("a", "b"))
                println(list.size)
                println(list[1])
                list.add("c")
                println(list.size)

                val set = CopyLinkedSet(listOf("x", "y"))
                println(set.size)
                println(set.contains("y"))

                val tree = CopyTreeSet(listOf("b", "a"))
                println(tree.size)
                println(tree.first())

                val map = CopyHashMap(mapOf("k" to 1, "j" to 2))
                println(map.size)
                println(map["j"])
                map["i"] = 3
                println(map.size)

                val linkedMap = CopyLinkedMap(mapOf("m" to 4))
                println(linkedMap.size)
                println(linkedMap["m"])
            }
            """,
            expectedOutput: "2\nb\n3\n2\ntrue\n2\na\n2\n2\n3\n1\n4\n",
            moduleName: "KCollectionCopyCtorDelegation",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCollectionToStringCallsElementOverrides() throws {
        try compileAndRunKotlin(
            """
            class V(val x: Int) {
                override fun toString(): String = "V$x"
            }
            data class D(val x: Int)
            data class W(val l: List<D>, val v: V)
            fun main() {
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
            """,
            expectedOutput: """
            V1
            D(x=1)
            [V1, V2]
            [D(x=1), D(x=2)]
            [V1]
            {k=V1}
            {V1=k}
            [[V1]]
            [V1]
            V1
            W(l=[D(x=1)], v=V2)
            (V1, D(x=2))
            [(V1, 2)]

            """
        )
    }
}
