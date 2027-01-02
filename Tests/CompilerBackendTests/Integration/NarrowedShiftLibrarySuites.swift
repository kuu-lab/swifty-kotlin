#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NarrowedShiftLibraryTests {
    private static let shiftLibrary = """
        package plib

        inline fun intUshr(a: Int, n: Int): Int = a ushr n
        inline fun intShl(a: Int, n: Int): Int = a shl n
        inline fun intShr(a: Int, n: Int): Int = a shr n
        inline fun uintShl(a: UInt, n: Int): UInt = a shl n
        inline fun uintShr(a: UInt, n: Int): UInt = a shr n
        inline fun ulongShl(a: ULong, n: Int): ULong = a shl n
        inline fun ulongShr(a: ULong, n: Int): ULong = a shr n
        inline fun longUshr(a: Long, n: Int): Long = a ushr n
        inline fun longShr(a: Long, n: Int): Long = a shr n
        """

    private static let middleLibrary = #"""
        package mid

        import plib.*

        fun midShifts(): String =
            "${intUshr(-8, 1)} ${intShl(-2000000000, 35)} ${uintShr(4000000000u, 35)} ${ulongShr(18000000000000000000uL, 3)}"

        inline fun midInline(a: Int, n: Int): Int = intUshr(a, n)
        """#

    private static let consumer = #"""
        import plib.*
        import mid.*

        fun main() {
            val i = -2000000000
            val u = 4000000000u
            val w = 18000000000000000000uL
            for (n in listOf(1, 35, -29)) {
                println("int ${intUshr(i, n)} ${intShl(i, n)} ${intShr(i, n)}")
                println("uint ${uintShl(u, n)} ${uintShr(u, n)}")
                println("ulong ${ulongShl(w, n)} ${ulongShr(w, n)}")
                println("long ${longUshr(-8L, n)} ${longShr(-8L, n)}")
            }
            println("literal ${intUshr(-1, 28)} ${intShl(1, 35)} ${uintShr(u, 35)}")
            println("mid ${midShifts()}")
            println("midInline ${midInline(-8, 1)}")
        }
        """#

    @Test
    func shiftsKeepTheirMeaningAcrossThreeModules() throws {
        let expected = [
            "int 1147483648 294967296 -1000000000",
            "uint 3705032704 2000000000",
            "ulong 17553255926290448384 9000000000000000000",
            "long 9223372036854775804 -4",
            "int 286870912 1179869184 -250000000",
            "uint 1935228928 500000000",
            "ulong 2900318160026599424 523868948",
            "long 536870911 -1",
            "int 286870912 1179869184 -250000000",
            "uint 1935228928 500000000",
            "ulong 2900318160026599424 523868948",
            "long 536870911 -1",
            "literal 15 8 500000000",
            "mid 2147483644 1179869184 500000000 2250000000000000000",
            "midInline 2147483644",
        ].joined(separator: "\n") + "\n"

        try withCompiledLibrary(source: Self.shiftLibrary, moduleName: "plib") { shiftPath in
            try withTemporaryFile(contents: Self.middleLibrary) { middleSource in
                let middleBase = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: middleBase + ".kklib") }
                let middle = try makeArtifactCompilationContext(
                    inputs: [middleSource],
                    moduleName: "mid",
                    emit: .library,
                    outputPath: middleBase,
                    searchPaths: [shiftPath]
                )
                try runToLowering(middle)
                try assertNoDiagnosticErrors(middle)
                try CodegenPhase().run(middle)

                try withTemporaryFile(contents: Self.consumer) { consumerSource in
                    let executable = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).path
                    defer { removeTestExecutable(atPath: executable) }
                    let consumer = try makeArtifactCompilationContext(
                        inputs: [consumerSource],
                        moduleName: "NarrowedShiftConsumer",
                        emit: .executable,
                        outputPath: executable,
                        searchPaths: [shiftPath, middleBase + ".kklib"]
                    )
                    try runToLowering(consumer)
                    try assertNoDiagnosticErrors(consumer)
                    try CodegenPhase().run(consumer)
                    try LinkPhase().run(consumer)

                    let result = try CommandRunner.run(executable: executable, arguments: [])
                    #expect(result.exitCode == 0)
                    #expect(result.stdout == expected)
                }
            }
        }
    }
}
#endif
