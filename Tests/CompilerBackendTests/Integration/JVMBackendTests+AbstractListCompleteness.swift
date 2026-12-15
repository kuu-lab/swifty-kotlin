#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func abstractListConcreteMembersDoNotRemainAbstract() throws {
        try assertJVMOutput(
            """
            class Singleton : AbstractList<Int>() {
                override val size: Int get() = 1
                override fun get(index: Int): Int = 42
            }
            fun main() { println(Singleton()[0]) }
            """,
            expected: "42\n",
            moduleName: "AbstractListCompleteness",
            inputName: "abstractList.kt",
            includeJVMRuntime: true
        )
    }

    @Test
    func genuinelyMissingAbstractListAncestorMemberStillErrors() throws {
        try assertJVMDiagnostics(
            """
        abstract class RequiredBase {
            abstract fun required(): Int
        }
        class Missing : RequiredBase()
        fun main() {}
        """,
            code: "KSWIFTK-SEMA-ABSTRACT",
            messageContains: "'required'"
        )
    }
}
#endif
