#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

struct KotlinMetadataD1DecodeLeanMigrationTests {

    @Test
    func stringArrayBoundariesDoNotAffectPackedDecode() {
        let units: [UInt16] = [0xFFFF, 2, 3, 4, 5, 6, 7, 8, 9]
        let whole = String(decoding: units, as: UTF16.self)
        let first = String(decoding: Array(units.prefix(4)), as: UTF16.self)
        let second = String(decoding: Array(units.dropFirst(4)), as: UTF16.self)
        let expected: [UInt8] = [0x01, 0xC1, 0x80, 0x50, 0x30, 0x1C, 0x10]
        #expect(JVMKotlinClassMetadata.decode([whole]) == expected)
        #expect(JVMKotlinClassMetadata.decode([first, second]) == expected)
    }
}
#endif
