#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func anonymousObjectsInTopLevelExtensionsUseFacadePackage(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        let source = """
            @file:kotlin.jvm.JvmName("Functions")
            package demo.facade
            interface Action { fun run(): Int }
            fun <T> Array<T>.make(): Action = object : Action { override fun run(): Int = 42 }
            fun String.make(): Action = object : Action { override fun run(): Int = 17 }
            class Owner { fun create(): Action = object : Action { override fun run(): Int = 23 } }
            fun main() {
                println(arrayOf(1).make().run())
                println("x".make().run())
                println(Owner().create().run())
            }
            """
        try assertJVMOutput(source, expected: "42\n17\n23\n", mode: mode, classpath: runtime.components(separatedBy: ":"), mainClass: "demo.facade.Functions", useJarLauncher: false)
    }
}
#endif
