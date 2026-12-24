#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func jvmStaticBridgeClassfilePolicyIsVisibleInJVMOutput() throws {
        let mode: EmitMode = .jvmClass
        func flags(in output: String, methodToken: String) -> UInt32? {
            guard let methodRange = output.range(of: methodToken),
                  let flagsRange = output[methodRange.upperBound...].range(of: "flags: (0x"),
                  let end = output[flagsRange.upperBound...].range(of: ")")
            else { return nil }
            return UInt32(output[flagsRange.upperBound..<end.lowerBound], radix: 16)
        }

        try withWorkspace { root in
            try runM4("""
            interface InterfaceHolder {
                companion object {
                    @JvmStatic fun interfaceAnswer(): Int = 7
                }
            }
            class Holder {
                companion object {
                    @JvmStatic fun unitTrace(): Unit { println("unit") }
                    @kotlin.jvm.JvmStatic @kotlin.jvm.JvmSynthetic fun hidden(): Int = 9
                    @JvmStatic private fun secret(): Int = 10
                }
            }
            fun main() {
                Holder.unitTrace()
                println(Holder.hidden())
                println(InterfaceHolder.interfaceAnswer())
            }
            """, expected: "unit\n9\n7\n", mode: .jvmClass, root: root)

            let classpath = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let holderDump = try javap(["-v", "-p", "-classpath", classpath, "Holder"])
            #expect(holderDump.exitCode == 0, "\(holderDump.stderr)")
            #expect(flags(in: holderDump.stdout, methodToken: " void unitTrace();") == 0x0019)
            #expect(flags(in: holderDump.stdout, methodToken: " int hidden();") == 0x1019)
            #expect(flags(in: holderDump.stdout, methodToken: " int secret();") == 0x001A)
            let positions = try [
                " void unitTrace();",
                " int hidden();",
                " int secret();",
            ].map { token in
                try #require(holderDump.stdout.range(of: token)?.lowerBound, Comment(rawValue: token))
            }
            #expect(positions == positions.sorted())

            let interfaceDump = try javap(["-v", "-p", "-classpath", classpath, "InterfaceHolder"])
            #expect(interfaceDump.exitCode == 0, "\(interfaceDump.stderr)")
            #expect(flags(in: interfaceDump.stdout, methodToken: " int interfaceAnswer();") == 0x0009)
        }
    }

}
#endif
