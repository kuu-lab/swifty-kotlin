@testable import CompilerCore
import Testing

#if canImport(Testing)
@Suite
struct JVMMetadataMemberSignatureTests {
    @Test(arguments: 0 ... 7)
    func onlyProtectedAndPublicMembersReadExplicitSignatures(visibility: Int) throws {
        let visible = visibility == 2 || visibility == 3
        let descriptor = visible ? signature(descriptorIndex: 2) : message(100, [0])
        let function = field(9, UInt64(visibility << 1)) + field(2, 0) + descriptor

        #expect(try sourceNames(function) == (visible ? ["jvmName()J": "member"] : [:]))
    }

    @Test(arguments: [5, 8, 13])
    func explicitDescriptorTakesPriorityOverReceiverOrSuspendAndSkipsTypeDecoding(marker: Int) throws {
        let function = field(2, 0) + receiverOrSuspend(marker)
            + signature(descriptorIndex: 2)
            + message(30, [0]) + message(6, [0]) + message(3, [0])

        #expect(try sourceNames(function) == ["jvmName()J": "member"])
    }

    @Test(arguments: [5, 8, 13])
    func receiverAndSuspendMembersWithoutExplicitDescriptorSkipReturnTypeDecoding(marker: Int) throws {
        let function = field(2, 0) + receiverOrSuspend(marker) + message(3, [0])

        #expect(try sourceNames(function).isEmpty)
    }

    @Test
    func unresolvedDescriptorFallsBackToTypesAndKeepsExplicitJvmName() throws {
        let intType = field(6, 3)
        let function = field(2, 0) + signature(descriptorIndex: 99)
            + message(6, message(3, intType)) + message(3, intType)

        #expect(try sourceNames(function) == ["jvmName(I)I": "member"])
    }

    @Test
    func fallbackDecodesParameterMessagesBeforeRejectingReceiver() {
        let function = field(2, 0) + receiverOrSuspend(5) + message(6, [0])

        #expect(throws: KlibFormatError.self) { try sourceNames(function) }
    }

    private func sourceNames(_ function: [UInt8]) throws -> [String: String] {
        let strings = ["member", "jvmName", "()J", "kotlin/Int"]
        let nameTable = message(1, field(1, UInt64(strings.count)))
        let payloadBytes = varint(UInt64(nameTable.count)) + nameTable + message(9, function)
        var payload = JVMKotlinMetadataPayload()
        payload.version = [2, 4]
        payload.data1 = [String(decoding: [0] + payloadBytes.map(UInt16.init), as: UTF16.self)]
        payload.data2 = strings
        return try payload.collidingMemberSourceNames(byteLimit: payloadBytes.count)
    }

    private func receiverOrSuspend(_ marker: Int) -> [UInt8] {
        switch marker {
        case 5: message(5, [])
        case 8: field(8, 0)
        default: field(9, 6 | (1 << 13))
        }
    }

    private func signature(descriptorIndex: UInt64) -> [UInt8] {
        message(100, field(1, 1) + field(2, descriptorIndex))
    }

    private func field(_ number: UInt64, _ value: UInt64) -> [UInt8] {
        varint(number << 3) + varint(value)
    }

    private func message(_ number: UInt64, _ bytes: [UInt8]) -> [UInt8] {
        varint((number << 3) | 2) + varint(UInt64(bytes.count)) + bytes
    }

    private func varint(_ value: UInt64) -> [UInt8] {
        if value < 128 { return [UInt8(value)] }
        return [UInt8(value & 127) | 128] + varint(value >> 7)
    }
}

#endif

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
