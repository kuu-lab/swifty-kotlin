@testable import CompilerCore
import Foundation
import Testing

@Suite("JVM static member Lean migration")
struct JVMStaticMembersLeanMigrationTests {

    @Test("Production frontend applies Lean policies to owner bridges")
    func productionFrontendUsesLeanPolicies() throws {
        let path = "/virtual/JvmStaticMembers.kt"
        let source = """
        interface InterfaceHolder {
            companion object {
                @JvmStatic fun interfaceAnswer(): Int = 7
            }
        }

        class Holder {
            companion object {
                @JvmStatic fun first(): Unit {}
                @JvmStatic suspend fun second(x: Int): Int = x
                @JvmStatic @JvmSynthetic fun hidden(): Unit {}
                fun notStatic(): Int = 0
            }
        }
        """
        let options = CompilerOptions(
            moduleName: "JvmStaticMembers",
            inputs: [path],
            outputPath: "/virtual/JvmStaticMembers.jar",
            emit: .jvmJar,
            target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)

        let holder = try #require(program.classes.first { $0.name == "Holder" })
        let bridges = holder.functions.filter { ["first", "second", "hidden"].contains($0.reference.name) }
        #expect(bridges.map(\.reference.name) == ["first", "second", "hidden"])
        #expect(bridges.map(\.access) == [0x0019, 0x0019, 0x1019])
        #expect(bridges.map(\.isSuspend) == [false, true, false])
        #expect(bridges.map { $0.reference.result == .unit } == [true, false, true])
        #expect(bridges.map(\.isJvmSynthetic) == [false, false, true])
        #expect(bridges.allSatisfy {
            !$0.isSynthetic && $0.isMetadataHidden && !$0.checksParameters
        })

        let interfaceHolder = try #require(program.classes.first { $0.name == "InterfaceHolder" })
        let interfaceBridge = try #require(interfaceHolder.functions.first { $0.reference.name == "interfaceAnswer" })
        #expect(interfaceBridge.access == 0x0009)
        #expect(interfaceBridge.isMetadataHidden)
    }
}
