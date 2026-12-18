#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitMemberExtensionPrefersTheBoundReceiverOverTheFunctionReceiver(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class Receiver(val rank: Int)
            class Owner(val base: Int) {
                fun Receiver.mark(): Int = rank * 10 + base
                fun Receiver.nested(): Int = with(Receiver(3)) { mark() }
                fun Receiver.direct(): Int = mark()
                fun run(other: Receiver) {
                    println(other.nested())
                    println(other.direct())
                }
            }
            fun main() { Owner(1).run(Receiver(2)) }
            """, expected: "31\n21\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func implicitJavaClassUsesTheActiveReceiver() throws {
        let source = """
        class Inspector {
            fun direct() = javaClass.simpleName
            fun sameClass() = javaClass == this.javaClass
            fun String.extension() = javaClass.simpleName
            fun wrapped() = "text".extension()
            fun shadowed(): String {
                val javaClass = "local"
                return javaClass
            }
        }
        fun main() {
            val inspector = Inspector()
            println(inspector.direct())
            println(inspector.sameClass())
            println(inspector.wrapped())
            println(inspector.shadowed())
        }
        """
        try assertJVMOutput(source, expected: "Inspector\ntrue\nString\nlocal\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitReceiverMemberPropertiesAndIteratorCall(mode: EmitMode) throws {
        try runRuntimeParity("""
        fun List<Int>.implicitSize(): Int = size
        fun List<Int>.implicitIteratorValue(): Int = iterator().next()
        fun MutableList<Int>.implicitMutableSize(): Int = size
        fun Set<Int>.implicitSetSize(): Int = size
        fun Collection<Int>.implicitCollectionSize(): Int = size
        fun Map<String, Int>.implicitSize(): Int = size
        fun IntArray.implicitSize(): Int = size
        fun String.implicitLength(): Int = length
        fun List<Int>.shadowedSize(): Int { val size = 9; return size }
        fun main() {
            println(listOf(1, 2).implicitSize())
            println(listOf(7, 8).implicitIteratorValue())
            println(mapOf("a" to 1).implicitSize())
            println(mutableListOf(3, 4).implicitMutableSize())
            println(setOf(5, 6).implicitSetSize())
            val collection: Collection<Int> = listOf(8, 9, 10)
            println(collection.implicitCollectionSize())
            println(intArrayOf(3, 4, 5).implicitSize())
            println("a😀".implicitLength())
            println(listOf(1).shadowedSize())
        }
        """, expected: "2\n7\n1\n2\n2\n3\n3\n3\n9\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitTextLengthPropertiesUseTheirBoundReceivers(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM4("""
            class Other
            fun withOther(block: Other.() -> Int): Int = Other().block()
            fun String.implicitLength(): Int = length
            fun CharSequence.sequenceLength(): Int = length
            fun String.nestedLength(): Int = withOther { length }
            fun String.shadowedLength(): Int { val length = 7; return length }
            class Holder(val length: Int) {
                fun String.score(): Int = length
                fun run(): Int = "text".score()
            }
            fun main() {
                println("a😀".implicitLength())
                val sequence: CharSequence = "text"
                println(sequence.sequenceLength())
                println("outer".nestedLength())
                println("x".shadowedLength())
                println(Holder(900).run())
            }
            """, expected: "3\n4\n5\n7\n4\n", mode: mode, root: root)
        }
    }
}
#endif
