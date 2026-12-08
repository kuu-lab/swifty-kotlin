#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func localNominalCapturesShareMutableDirectAndUnitStorage(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11(
                """
                fun main() {
                    var mutable = 1
                    val direct = 4
                    val unitValue = Unit

                    class Local {
                        fun update() {
                            mutable += 2
                        }
                        fun read(): String {
                            val unitIsSame = unitValue === Unit
                            return "$mutable|$direct|$unitIsSame"
                        }
                    }
                    val local = Local()
                    local.update()
                    println(local.read())
                    println(mutable)
                }
                """,
                expected: "3|4|true\n3\n",
                mode: mode,
                root: root
            )
        }
    }
}
#endif
