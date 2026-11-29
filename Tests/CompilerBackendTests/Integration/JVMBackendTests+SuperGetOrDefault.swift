#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func superGetOrDefaultUsesClassAndInterfaceDispatch(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try assertJVM("""
        open class BaseMap : MutableMap<String, String> by mutableMapOf()
        class ChildMap : BaseMap() {
            fun lookupFromClass(): String = super.getOrDefault("missing", "class fallback")
        }
        open class QualifiedBaseMap(backing: MutableMap<String, String>) : MutableMap<String, String> by backing
        class QualifiedChildMap : QualifiedBaseMap(mutableMapOf()), MutableMap<String, String> by mutableMapOf() {
            fun lookupFromInterface(): String = super<MutableMap>.getOrDefault("missing", "interface fallback")
        }

        fun main() {
            println(ChildMap().lookupFromClass())
            println(QualifiedChildMap().lookupFromInterface())
        }
        """, "class fallback\ninterface fallback\n", mode: mode, classpath: runtime.components(separatedBy: ":"))
    }
}
#endif
