#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4529PathFactoriesAndQueries() throws {
        let source = #"""
        import java.nio.file.Path
        import kotlin.io.path.Path
        import kotlin.io.path.absolute
        import kotlin.io.path.isRegularFile
        import kotlin.io.path.notExists

        fun describe(path: Path): String = "${path.absolute()}|${path.notExists()}|${path.isRegularFile()}"

        fun main() {
            println(describe(Path("/tmp")))
            println(describe(Path("/etc/hosts")))
            println(describe(Path("/tmp/kswiftk-kuu4529-missing")))
        }
        """#
        try withWorkspace { root in
            try runM11(source, expected: "/tmp|false|false\n/etc/hosts|false|true\n/tmp/kswiftk-kuu4529-missing|true|false\n", mode: .jvmClass, root: root)
        }
    }
}
#endif
