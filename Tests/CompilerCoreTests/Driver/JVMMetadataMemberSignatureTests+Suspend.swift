@testable import CompilerCore
import Testing

extension JVMMetadataMemberSignatureTests {
    @Test(arguments: [0, 1, 2, 3])
    func suspendTypeParametersRegisterNamesBeforeBounds(variant: Int) throws {
        func varint(_ value: UInt64) -> [UInt8] {
            if value < 128 { return [UInt8(value)] }
            return [UInt8(value & 127) | 128] + varint(value >> 7)
        }
        func field(_ number: UInt64, _ value: UInt64) -> [UInt8] {
            varint(number << 3) + varint(value)
        }
        func message(_ number: UInt64, _ bytes: [UInt8]) -> [UInt8] {
            varint((number << 3) | 2) + varint(UInt64(bytes.count)) + bytes
        }

        let descriptor = "(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;"
        let strings = ["source", "jvmName", descriptor, "T", "R", "kotlin/Comparable"]
        let nameTable = message(1, field(1, UInt64(strings.count)))
        // T's bound references R, whose name appears in the following parameter.
        let bound = field(6, 5) + message(2, message(2, field(7, 1)))
        let first = field(1, 0) + field(2, 3)
            + (variant == 1 ? field(3, 1) : [])
            + (variant == 2 ? field(6, 99) : message(5, variant == 3 ? [0] : bound))
        let second = field(1, 1) + field(2, 4)
        let function = field(9, 1 << 13) + field(2, 0)
            + message(100, field(1, 1) + field(2, 2))
            + message(4, first) + message(4, second)
            + message(3, field(7, 0))
        let payloadBytes = varint(UInt64(nameTable.count)) + nameTable + message(9, function)
        var payload = JVMKotlinMetadataPayload()
        payload.version = [2, 4]
        payload.data1 = [String(decoding: [0] + payloadBytes.map(UInt16.init), as: UTF16.self)]
        payload.data2 = strings
        let table = try #require(try payload.functionTable(byteLimit: payloadBytes.count))

        if variant == 3 {
            #expect(throws: KlibFormatError.self) { try payload.suspendFunctions(in: table) }
            return
        }
        let functions = try payload.suspendFunctions(in: table)
        if variant != 0 {
            #expect(functions.isEmpty)
            return
        }
        let info = try #require(functions["jvmName" + descriptor])
        #expect(info.name == "source")
        #expect(info.typeParameters.map(\.name) == ["T", "R"])
        #expect(info.typeParameters.map(\.bounds) == [["kotlin.Comparable<`R`>"], []])
        #expect(info.sourceResult == "`T`")
        #expect(info.result == .reference("java/lang/Object", nullable: true))
    }
}
