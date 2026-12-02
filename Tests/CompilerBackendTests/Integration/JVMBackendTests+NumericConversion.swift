#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func numericConversionMatchesLegacyBytesAndFailures() throws {
        let kinds: [JVMValueType] = [
            .int, .long, .float, .double, .boolean, .byte, .short, .char,
            .uint, .ulong, .ubyte, .ushort, .unit,
        ]
        let function = JVMFunction(
            reference: JVMFunctionReference(name: "test", parameters: [], result: .unit),
            isPrivate: false, locals: [], parameterCount: 0, instructions: [], parameterNames: [], isInternal: false
        )
        for source in kinds {
            for target in kinds {
                let emitter = JVMMethodEmitter(function: function, owner: "Example", pool: JVMConstantPool())
                let legacy = JVMMethodEmitter(function: function, owner: "Example", pool: JVMConstantPool())
                let expected = Result { try emitLegacyNumericConversion(from: source, to: target, with: legacy) }
                let actual = Result { try emitter.conversion(source, target) }
                let pair: Comment = "\(source) to \(target)"

                switch (expected, actual) {
                case (.success, .success): break
                case let (.failure(expectedError as JVMEmissionError), .failure(actualError as JVMEmissionError)):
                    #expect(actualError.description == expectedError.description, pair)
                default: Issue.record("Expected \(expected), received \(actual) for \(source) to \(target)")
                }
                #expect(emitter.assembler.code.data == legacy.assembler.code.data, pair)
                var actualPool = JVMBytes()
                emitter.pool.write(to: &actualPool)
                var expectedPool = JVMBytes()
                legacy.pool.write(to: &expectedPool)
                #expect(actualPool.data == expectedPool.data, pair)
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func numericConversionExecutesWithJVMCategoriesAndUnsignedHelpers(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun widenUint(value: UInt): Long = value.toLong()
            fun uintFloat(value: UInt): Float = value.toFloat()
            fun ulongFloat(value: ULong): Float = value.toFloat()
            fun floatUInt(value: Float): UInt = value.toUInt()
            fun floatULong(value: Float): ULong = value.toULong()
            fun narrowByte(value: Double): Byte = value.toInt().toByte()
            fun narrowChar(value: Long): Char = value.toInt().toChar()
            fun main() {
                println(widenUint(UInt.MAX_VALUE))
                println(UByte.MAX_VALUE.toInt())
                println(UShort.MAX_VALUE.toLong())
                println(uintFloat(UInt.MAX_VALUE).toLong())
                println(ulongFloat(ULong.MAX_VALUE) > Long.MAX_VALUE.toFloat())
                println(floatUInt(4294967296.0f))
                println(floatULong(42.9f))
                println(narrowByte(255.75))
                println(narrowChar(-1L).code)
            }
            """, expected: "4294967295\n255\n65535\n4294967296\ntrue\n4294967295\n42\n-1\n65535\n", mode: mode, root: root)
        }
    }

    // The pre-migration numeric branch of JVMMethodEmitter.conversion.
    private func emitLegacyNumericConversion(
        from source: JVMValueType, to target: JVMValueType, with emitter: JVMMethodEmitter
    ) throws {
        if source == target { return }
        if source == .ubyte { try emitter.mask(255) }
        if source == .ushort { try emitter.mask(65535) }
        let from = source.stackType, to = target.stackType
        if [.float, .double].contains(to), [.uint, .ulong].contains(source) {
            try emitter.invoke("kotlin/UnsignedKt", source == .uint ? "uintToDouble" : "ulongToDouble", "(" + source.descriptor + ")D")
            if to == .float { emitter.assembler.code.u1(0x90) }
        } else if [.float, .double].contains(from), [.uint, .ulong].contains(target) {
            if from == .float { emitter.assembler.code.u1(0x8D) }
            try emitter.invoke("kotlin/UnsignedKt", target == .uint ? "doubleToUInt" : "doubleToULong", "(D)" + target.descriptor)
        } else if from != to {
            let opcodes: [JVMValueType: [JVMValueType: UInt8]] = [
                .int: [.long: 0x85, .float: 0x86, .double: 0x87],
                .long: [.int: 0x88, .float: 0x89, .double: 0x8A],
                .float: [.int: 0x8B, .long: 0x8C, .double: 0x8D],
                .double: [.int: 0x8E, .long: 0x8F, .float: 0x90],
            ]
            guard let opcode = opcodes[from]?[to] else { throw JVMEmissionError.limit("Unsupported JVM numeric conversion.") }
            emitter.assembler.code.u1(opcode)
            if source == .uint && to == .long {
                emitter.assembler.code.u1(0x14)
                emitter.assembler.code.u2(try emitter.pool.constant(.long(4294967295)))
                emitter.assembler.code.u1(0x7F)
            }
        }
        if [.byte, .ubyte].contains(target) { emitter.assembler.code.u1(0x91) }
        else if [.short, .ushort].contains(target) { emitter.assembler.code.u1(0x93) }
        else if target == .char { emitter.assembler.code.u1(0x92) }
    }
}
#endif
