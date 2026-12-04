#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func bitIntrinsicPreservesNullableReceiversAndEvaluationOrder(withStdlibOnClasspath: Bool) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.toBits as canonicalBits

            fun Float.toBits(): Int = 777

            fun floatOrNull(present: Boolean): Float? {
                println("float")
                return if (present) Float.fromBits(0x7FC00123) else null
            }

            fun doubleOrNull(present: Boolean): Double? {
                println("double")
                return if (present) Double.fromBits(0x7FF8000000000123L) else null
            }

            fun companion(): Float.Companion {
                println("companion")
                return Float.Companion
            }

            fun payload(): Int {
                println("argument")
                return 0x7FC00123
            }

            fun main() {
                println(floatOrNull(false)?.toRawBits())
                println(floatOrNull(true)?.toRawBits())
                println(floatOrNull(true)?.canonicalBits())
                println(doubleOrNull(false)?.canonicalBits())
                println(doubleOrNull(true)?.toRawBits())
                println(doubleOrNull(true)?.canonicalBits())
                println(companion().fromBits(payload()).toRawBits())
                println(1.5f.toBits())
            }
            """
            let classpath = withStdlibOnClasspath ? [library.path] : []
            let app = try m22Build(root: root, sources: [("consumer.kt", source)], name: "app.jar", classpath: classpath)
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let run = try java(["-cp", app.0.path + ":" + library.path, "ConsumerKt"])
            let expected = [
                "float", "null", "float", "2143289635", "float", "2143289344",
                "double", "null", "double", "9221120237041090851", "double", "9221120237041090560",
                "companion", "argument", "2143289635", "777", "",
            ].joined(separator: "\n")
            #expect(run.stdout == expected)
            #expect(run.stderr.isEmpty)
        }
    }
}
#endif
