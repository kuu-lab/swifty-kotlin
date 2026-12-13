#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitMemberPropertiesUseLeanReceiverAndActionPlans(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class ImplicitPropertyOwner(val size: Int) {
                fun contextualSize(): Int = with(listOf(1, 2, 3)) { size }
                fun List<Int>.extensionSize(): Int = size
                fun extensionSize(): Int = listOf(1, 2, 3).extensionSize()
                fun thisSize(): Int = size
                fun thisClassName(): String = javaClass.simpleName
            }

            class UserProperties(val length: String, val code: String, val size: Int, val javaClass: String) {
                fun read(): String = "$length:$code:$size:$javaClass"
            }

            fun String.extensionLength(): Int = length
            fun String.extensionClassName(): String = javaClass.simpleName

            fun main() {
                val owner = ImplicitPropertyOwner(41)
                println(owner.contextualSize())
                println(owner.extensionSize())
                println(owner.thisSize())
                println(owner.thisClassName())
                println(with("abc") { length })
                println("abcd".extensionLength())
                println(with('K') { code })
                println(with(arrayOf(1, 2, 3)) { size })
                println(with(listOf(1, 2)) { size })
                println(with(mapOf("a" to 1)) { size })
                println(with(StringBuilder("x")) { javaClass.simpleName })
                println("x".extensionClassName())
                println(with("abc") { val length = 17; length })
                println(with(Any()) { val javaClass = "local"; javaClass })
                println(UserProperties("user-length", "user-code", 23, "user-class").read())
            }
            """, expected: """
            3
            3
            41
            ImplicitPropertyOwner
            3
            4
            75
            3
            2
            1
            StringBuilder
            String
            17
            local
            user-length:user-code:23:user-class
            """ + "\n", mode: mode, root: root)
        }
    }
}
#endif
