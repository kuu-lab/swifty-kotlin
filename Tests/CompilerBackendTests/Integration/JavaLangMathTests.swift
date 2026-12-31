import Foundation
import Testing
@testable import CompilerCore

@Suite
struct JavaLangMathTests {
    @Test
    func commonMathAndIntegerHelpersAreAvailable() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourcePath = directory.appendingPathComponent("consumer.kt").path
        let outputPath = directory.appendingPathComponent("consumer").path
        let source = """
        fun main() {
            println(java.lang.Math.E > 2.7)
            println(Math.PI == kotlin.math.PI)
            println(Math.abs(-5) == 5 && Math.abs(-6L) == 6L)
            println(Math.max(1, 2) == 2 && Math.min(1L, 2L) == 1L)
            println(Math.max(1.0f, 2.0f) == 2.0f && Math.min(1.0, 2.0) == 1.0)
            println(Math.sqrt(4.0) == 2.0 && Math.pow(2.0, 3.0) == 8.0)
            println(Math.sin(0.0) == 0.0 && kotlin.math.abs(Math.cbrt(27.0) - 3.0) < 1e-15)
            println(Math.round(2.5f) == 3 && Math.round(2.5) == 3L)
            println(Math.rint(2.5) == 2.0 && Math.rint(-2.5) == -2.0)
            println(Math.getExponent(1.0) == 0 && Math.getExponent(0.0f) == -127)
            check(Math.getExponent(-0.0) == -1023 && Math.getExponent(Double.MIN_VALUE) == -1023)
            check(Math.getExponent(Double.POSITIVE_INFINITY) == 1024 && Math.getExponent(Double.NaN) == 1024)
            check(Math.getExponent(-0.0f) == -127 && Math.getExponent(Float.MIN_VALUE) == -127)
            check(Math.getExponent(Float.NEGATIVE_INFINITY) == 128 && Math.getExponent(Float.NaN) == 128)
            println(Math.copySign(1.0, -0.0) < 0.0 && Math.nextAfter(1.0, 2.0) > 1.0)
            println(Math.scalb(1.5, 3) == 12.0 && Math.fma(2.0, 3.0, 4.0) == 10.0)
            println(Math.addExact(20, 22) == 42 && Math.multiplyExact(6L, 7) == 42L)
            println(Math.multiplyHigh(-2L, 3L) == -1L)
            println(Math.floorDiv(-4, 3) == -2 && Math.floorMod(-4L, 3) == 2)
            println(Math.clamp(5, 1, 4) == 4)
            println(Math.random() >= 0.0 && Math.random() < 1.0)
            println(Math.TAU == Math.PI * 2.0)
            println(kotlin.math.abs(Math.asinh(1.0) - 0.881373587019543) < 1e-15)
            println(Math.ceilDiv(-4, 3) == -1 && Math.ceilMod(-4L, 3) == -1)
            println(Math.floorDivExact(-4, 3) == -2 && Math.ceilDivExact(-4, 3) == -1)
            println(Math.divideExact(42, 2) == 21 && Math.powExact(3, 4) == 81)
            println(Math.unsignedPowExact(-1, 1) == -1 && Math.unsignedMultiplyExact(2L, 3L) == 6L)
            check(Math.powExact(-3L, 3) == -27L)
            check(Math.powExact(Int.MIN_VALUE, 1) == Int.MIN_VALUE)
            check(Math.unsignedPowExact(-1L, 0) == 1L)
            check(Math.unsignedPowExact(-1L, 1) == -1L)
            check(Math.unsignedPowExact(2, 31) == Int.MIN_VALUE)
            check(Math.unsignedPowExact(2L, 63) == Long.MIN_VALUE)
            try {
                Math.powExact(1, -1)
                error("expected negative exponent")
            } catch (e: ArithmeticException) {
                check(e.message == "negative exponent")
            }
            try {
                Math.unsignedPowExact(2, 32)
                error("expected unsigned integer overflow")
            } catch (e: ArithmeticException) {
                check(e.message == "unsigned integer overflow")
            }
            try {
                Math.unsignedPowExact(2L, 64)
                error("expected unsigned long overflow")
            } catch (e: ArithmeticException) {
                check(e.message == "unsigned long overflow")
            }
            check(Math.unsignedMultiplyExact(1L, -1) == 0xffff_ffffL)
            check(Math.unsignedMultiplyExact(-1L, 1) == -1L)
            check(Math.unsignedMultiplyExact(Long.MIN_VALUE, 0) == 0L)
            check(Math.unsignedMultiplyExact(2L, Int.MIN_VALUE) == 0x1_0000_0000L)
            try {
                Math.unsignedMultiplyExact(Long.MIN_VALUE, 2)
                error("expected unsigned long overflow")
            } catch (e: ArithmeticException) {
                check(e.message == "unsigned long overflow")
            }
            println(Math.unsignedMultiplyHigh(-1L, 2L) == 1L && Math.clamp(9L, 1, 7) == 7)
        }
        """
        try source.write(toFile: sourcePath, atomically: true, encoding: .utf8)

        let options = CompilerOptions(
            moduleName: "KUU3342Math",
            inputs: [sourcePath],
            outputPath: outputPath,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: false
        )
        let result = try compileAndRunBackendExecutable(options: options, executable: outputPath)
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout == Array(repeating: "true", count: 24).joined(separator: "\n") + "\n")
        #expect(result.stderr.isEmpty, "stderr: \(result.stderr)")
    }


}
