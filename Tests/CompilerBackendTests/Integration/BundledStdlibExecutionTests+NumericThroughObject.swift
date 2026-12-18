#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func numericArrayIncrementMatchesPinnedKotlin(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimizationLevel = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("kuu_2268_numeric_array_increment.kt", file: #filePath)
        let syntheticCase = try #require(source.range(of: "\nfun byteArrayIncrementProducesTwo"))
        let upstreamOriginal = source[..<syntheticCase.lowerBound]
        #expect(FileFingerprint.sha256Hex(Data(upstreamOriginal.utf8))
                == "b9b067b4ab364d08ba4c6cf0196058a3eef0fcdbddef21f077c68718d711613e")

        if allowDefaultStdlibLibrary {
            TestStdlibCache.shared.prepare()
        }
        try compileAndRunKotlin(
            source,
            expectedOutput: "OK\nOK\nOK\n",
            moduleName: "KUU2268NumericArrayIncrement",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optimizationLevel == 0 ? .O0 : .O2
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func objectAndCompanionCustomAccessorIncDecMatchReference() throws {
        try compileAndRunKotlin(
            try diffCaseSource("object_companion_custom_accessor_incdec.kt", file: #filePath),
            expectedOutput: try diffCaseSource("object_companion_custom_accessor_incdec.expected", file: #filePath),
            moduleName: "KUU2860ObjectCompanionAccessorIncDec",
            allowDefaultStdlibLibrary: true,
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testObjectLiteralCapturesPrimaryConstructorProperty(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        try compileAndRunKotlin(
            """
            class Counter(private val limit: Int) : MutableIterable<Int> {
                override fun iterator(): MutableIterator<Int> {
                    return object : MutableIterator<Int> {
                        var index = 0

                        override fun hasNext(): Boolean = index < limit
                        override fun next(): Int = index++
                        override fun remove() {}
                    }
                }
            }

            fun main() {
                val iterator: MutableIterator<Int> = Counter(3).iterator()
                println(iterator.hasNext())
                println(iterator.next())
                println(iterator.hasNext())
                println(iterator.next())
                println(iterator.hasNext())
                println(iterator.next())
                println(iterator.hasNext())
            }
            """,
            expectedOutput: "true\n0\ntrue\n1\ntrue\n2\nfalse\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testNamedObjectImplicitSetterAndLazyDelegateAccess(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            object Foo {
                var log = ""
                var x: Int
                    get() = 0
                    set(value) { log += "s" }
                fun writeImplicitly(): Int {
                    x = 5
                    return x
                }
            }

            object Delegated {
                val z: Int by lazy { 7 }
            }

            fun main() {
                println(Foo.writeImplicitly())
                println(Foo.log)
                println(Delegated.z)
                println(Delegated.z)
            }
            """,
            expectedOutput: "0\ns\n7\n7\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
#endif
