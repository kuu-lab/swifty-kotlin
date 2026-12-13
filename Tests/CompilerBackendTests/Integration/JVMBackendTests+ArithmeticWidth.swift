#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func integerArithmeticOverflowsBeforeContextualLongConversion(mode: EmitMode) throws {
        let source = """
        fun overflow(): Long = 2147483647 + 1
        fun main() {
            val sum: Long = 2147483647 + 1
            val product: Long = 100000 * 100000
            println(sum); println(overflow()); println(product)
            println(2147483647L + 1L)
            println(Long.MAX_VALUE + 1L); println(Long.MIN_VALUE - 1L)
            println('a' - 'b'); println('a' + 2); println('a' - 2)
            println(2 + 3); println(7.5 / 2.5)
        }
        """
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: "-2147483648\n-2147483648\n1410065408\n2147483648\n-9223372036854775808\n9223372036854775807\n-1\nc\n_\n5\n3.0\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
