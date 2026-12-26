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

extension JVMBackendTests {


    @Test(arguments: [
        "fun <T : Any> bad(v: T) = v * v",
        "fun <T : Number> bad(v: T) = v * v",
        "fun <T : Double?> bad(v: T) = v * v",
        "fun <T : Number?> bad(v: T) = v * v",
    ])
    func numericCarrierRecognitionDoesNotAcceptNonNumericBounds(source: String) throws {
        try assertJVMDiagnostics(source, severity: .error, forbidICE: true)
    }
}
#endif
