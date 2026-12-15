#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct MemberPropertyRecheckLeanTests {
    @Test(arguments: Array(UInt8(0) ..< 32))
    func matchesPreviousSchedule(flags: UInt8) throws {
        let binding = try #require(MemberPropertyRecheckScalar(resolve: LeanParser.resolveFeatureSymbol))
        let input = MemberPropertyRecheckInput(
            hasGetter: flags & 1 != 0,
            hasInitializer: (flags >> 1) & 1 != 0,
            hasDelegate: (flags >> 2) & 1 != 0,
            hasBackingField: (flags >> 3) & 1 != 0,
            hasNestedClasses: (flags >> 4) & 1 != 0
        )
        let accessorRecheck = input.hasGetter && !input.hasInitializer
            && !input.hasDelegate && !input.hasBackingField
        let nestedClassRecheck = input.hasNestedClasses && (input.hasInitializer || input.hasDelegate)

        let result = try #require(binding.call(input))
        #expect(result.recheck == (accessorRecheck || nestedClassRecheck))
    }
}
#endif
