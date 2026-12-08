#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmForLoopReadsMaterializedLongRangeFromRepositoryStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
        fun main() {
            val range = Long.MAX_VALUE - 1L..Long.MAX_VALUE
            for (value in range) println(value)
            val empty = Long.MAX_VALUE..0L
            for (value in empty) error("empty range yielded " + value)
        }
        """
        try assertJVMOutput(source, expected: "9223372036854775806\n9223372036854775807\n", moduleName: "M22", inputName: "Main.kt", classpath: [stdlib.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
