@testable import CompilerCore
import Testing

@Suite struct JVMScalarConstantLeanMigrationTests {
    @Test func pinsExactBoundaryBitPatterns() throws {
        let cases: [(components: [String], member: String, bits: UInt64)] = [
            (["kotlin", "Byte"], "MIN_VALUE", 0xFFFFFF80),
            (["kotlin", "Byte"], "MAX_VALUE", 0x7F),
            (["kotlin", "Short"], "MIN_VALUE", 0xFFFF8000),
            (["kotlin", "Short"], "MAX_VALUE", 0x7FFF),
            (["kotlin", "Int"], "MIN_VALUE", 0x80000000),
            (["kotlin", "Int"], "MAX_VALUE", 0x7FFF_FFFF),
            (["kotlin", "Long"], "MIN_VALUE", 0x8000_0000_0000_0000),
            (["kotlin", "Long"], "MAX_VALUE", 0x7FFF_FFFF_FFFF_FFFF),
            (["kotlin", "UByte"], "MAX_VALUE", 0xFFFF_FFFF),
            (["kotlin", "UShort"], "MAX_VALUE", 0xFFFF_FFFF),
            (["kotlin", "UInt"], "MAX_VALUE", 0xFFFF_FFFF),
            (["kotlin", "ULong"], "MAX_VALUE", 0xFFFF_FFFF_FFFF_FFFF),
            (["kotlin", "Char"], "MIN_VALUE", 0),
            (["kotlin", "Char"], "MAX_VALUE", 0xFFFF),
        ]
        for (components, member, bits) in cases {
            let plan = try LeanJVMScalarConstant.plan(components: components, member: member, nonUserOrigin: false).get()
            #expect(plan?.bits == bits, "\(components) \(member)")
        }
    }
}
