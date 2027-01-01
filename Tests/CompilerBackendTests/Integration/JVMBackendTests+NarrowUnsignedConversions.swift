#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func narrowUnsignedExtensionsResolveCallsAndReferences() throws {
        let cases = [
            ("Byte", "UByte", "128"),
            ("Byte", "UShort", "65408"),
            ("Byte", "UInt", "4294967168"),
            ("Byte", "ULong", "18446744073709551488"),
            ("Short", "UByte", "0"),
            ("Short", "UShort", "32768"),
            ("Short", "UInt", "4294934528"),
            ("Short", "ULong", "18446744073709518848")
        ]
        var declarations = [String]()
        var calls = [String]()
        var expected = ""
        for (receiver, target, result) in cases {
            let name = receiver + target
            let value = receiver.lowercased()
            declarations.append("""
            fun \(receiver).implicit\(name)(): \(target) = to\(target)()
            fun unbound\(name)(): (\(receiver)) -> \(target) = \(receiver)::to\(target)
            fun bound\(name)(x: \(receiver)): () -> \(target) = x::to\(target)
            fun safe\(name)(x: \(receiver)?): \(target)? = x?.to\(target)()
            """)
            calls.append("""
                val captured\(name) = \(value)::to\(target)
                val inferred\(name) = \(receiver)::to\(target)
                println(\(value).to\(target)().toString())
                println(\(value).implicit\(name)().toString())
                println(unbound\(name)()(\(value)).toString())
                println(bound\(name)(\(value))().toString())
                println(captured\(name)().toString())
                println(inferred\(name)(\(value)).toString())
                println(safe\(name)(\(value))?.toString())
                println(safe\(name)(null)?.toString())
            """)
            expected += String(repeating: result + "\n", count: 7) + "null\n"
        }
        try runRuntimeParity("""
        \(declarations.joined(separator: "\n"))
        fun main() {
            val byte: Byte = -128
            val short: Short = -32768
        \(calls.joined(separator: "\n"))
        }
        """, expected: expected, mode: .jvmJar)
    }

    @Test
    func narrowUnsignedJvmFacadesKeepInlineOnlyCarriers() throws {
        let library = try ownStdlibRuntime()
        for (target, result) in [("UByte", "B"), ("UShort", "S"), ("UInt", "I"), ("ULong", "J")] {
            let abi = try javap(["-v", "-p", "-classpath", library.path, "kotlin.\(target)Kt"])
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            let lines = abi.stdout.components(separatedBy: "\n")
            for (receiver, argument) in [("byte", "B"), ("short", "S")] {
                let start = try #require(lines.firstIndex { $0.hasSuffix(" to\(target)(\(receiver));") })
                let method = lines.dropFirst(start).prefix { !$0.isEmpty }.joined(separator: "\n")
                #expect(method.contains("descriptor: (\(argument))\(result)"))
                #expect(method.contains("ACC_PRIVATE, ACC_STATIC, ACC_FINAL"))
                #expect(method.contains("kotlin.internal.InlineOnly"))
            }
        }
    }

    @Test
    func lexicalUnsignedConversionsWinOverJvmExtensions() throws {
        try assertJVMOutput("""
        fun Byte.toUInt(): String = "local"
        fun Byte?.toUInt(): String = "nullable"
        fun Byte.implicit(): String = toUInt()
        fun reference(x: Byte): () -> String = x::toUInt
        fun safe(x: Byte?): String? = x?.toUInt()
        fun Short.toULong(): ULong = 7UL
        fun main() {
            val byte: Byte = -1
            val absent: Byte? = null
            val short: Short = -2
            println(byte.toUInt())
            println(safe(byte))
            println(byte.implicit())
            println(reference(byte)())
            println(absent.toUInt())
            println(short.toULong().toString())
        }
        """, expected: "local\nlocal\nlocal\nlocal\nnullable\n7\n", classpath: [try ownStdlibRuntime().path])
    }
}
#endif
