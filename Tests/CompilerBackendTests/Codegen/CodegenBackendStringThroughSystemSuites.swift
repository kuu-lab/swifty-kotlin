#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing


@Suite
struct CodegenBackendSystemTimingCompatibilityTests {
    @Test
    func supportedMeasurementsStillExecute() throws {
        let source = """
        import kotlin.system.measureTimeMillis
        import kotlin.system.measureNanoTime
        fun main() {
            var count = 0
            val millis = measureTimeMillis { count += 1 }
            val nanos = measureNanoTime { count += 2 }
            println(millis >= 0)
            println(nanos >= 0)
            println(count)
        }
        """
        try assertKotlinOutput(
            source, moduleName: "SystemTimingCompatibility", expected: "true\ntrue\n3\n",
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
