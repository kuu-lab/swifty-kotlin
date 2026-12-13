@testable import CompilerCore
import Testing

@Suite struct JVMScalarConstantLeanMigrationTests {
    @Test func pinsExactBoundaryBitPatterns() throws {
        let plan = try LeanJVMScalarConstant.plan(components: ["kotlin", "ULong"], member: "MAX_VALUE", nonUserOrigin: false).get()
        #expect(plan?.bits == 0xFFFF_FFFF_FFFF_FFFF)
    }
}
