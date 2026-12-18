#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    // HashMap iteration order depends on its table size, so the repository
    // stdlib's hashMapOf must size the map like kotlin-stdlib does, including
    // maps that start empty and grow afterwards.
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func hashMapOfIterationOrderMatchesKotlinStdlibAfterGrowth(mode: EmitMode) throws {
        try runRuntimeParity("""
        fun main() {
            val keys = listOf("z", "a", "q", "b", "y", "c", "p")

            val empty = hashMapOf<String, Int>()
            for (k in keys) empty.put(k, k.length)
            println(empty)

            val noPairs: HashMap<String, Int> = hashMapOf(*arrayOf<Pair<String, Int>>())
            for (k in keys) noPairs.put(k, k.length)
            println(noPairs)

            val one = hashMapOf("z" to 0)
            for (k in keys.drop(1)) one.put(k, k.length)
            println(one)

            println(hashMapOf("z" to 5, "a" to 1, "b" to 2, "c" to 3))
        }
        """, expected: "{p=1, a=1, q=1, b=1, c=1, y=1, z=1}\n{p=1, a=1, q=1, b=1, c=1, y=1, z=1}\n{p=1, a=1, q=1, b=1, c=1, y=1, z=0}\n{a=1, z=5, b=2, c=3}\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test
    func hashSetOfFactoriesLinkAgainstOwnStdlib() throws {
        try runRuntimeParity("""
        fun main() {
            val empty = hashSetOf<Int>()
            println(empty.isEmpty())

            val values = hashSetOf(1, 2, 2)
            println(values.size)
            println(values is HashSet<*>)
            println(values is MutableSet<*>)
            println(values.add(3))
            println(values.size)
            println(hashSetOf(1, 8))
        }
        """, expected: "true\n2\ntrue\ntrue\ntrue\n3\n[8, 1]\n", mode: .jvmJar)
        
    }

    @Test
    func hashSetOfFactoriesResolveWithIncludedRuntime() throws {
        let source = """
        fun main() {
            println(hashSetOf<Int>().isEmpty())
            val values = hashSetOf(1, 8)
            println(values)
            println(values is HashSet<*>)
            println(values is MutableSet<*>)
        }
        """

        try assertJVMOutput(source, expected: "true\n[8, 1]\ntrue\ntrue\n", includeJVMRuntime: true)
    }
}

extension JVMBackendTests {
    @Test
    func stringHexDecodingExtensionsCompileAndRun() throws {
        try assertJVM("""
        fun main() {
            println("ff".hexToInt())
            println("100000000".hexToLong())
            println("ff".hexToShort())
            println("ff".hexToUByte())
            println("ffff".hexToUShort())
        }
        """, "255\n4294967296\n255\n255\n65535\n", includeJVMRuntime: true)
    }
}
#endif
