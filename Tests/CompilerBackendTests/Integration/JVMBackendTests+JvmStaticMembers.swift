#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jvmStaticCompanionCallsPreserveDefaultsAndReceiverEffects(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM4("""
            var observed = 0
            class Holder {
                companion object {
                    @JvmStatic fun twice(x: Int): Int = x * 2
                    @JvmStatic fun greet(name: String = "world"): String = "hi " + name
                }
            }
            object Counter {
                var calls = 0
                @JvmStatic fun bump(x: Int): Int { calls += 1; return x + 1 }
            }
            fun fetch(): Counter { observed += 1; return Counter }
            fun main() {
                println(Holder.Companion.twice(5))
                println(Holder.Companion.greet())
                println(Holder.Companion.greet("sushi"))
                println(fetch().bump(4))
                println(observed)
                println(Counter.calls)
            }
            """, expected: "10\nhi world\nhi sushi\n5\n1\n1\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jvmStaticBridgeClassfilePolicyIsVisibleInJVMOutput(mode: EmitMode) throws {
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
            """, expected: "unit\n9\n7\n", mode: mode, root: root)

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
