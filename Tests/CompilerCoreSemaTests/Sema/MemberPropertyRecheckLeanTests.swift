#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct MemberPropertyRecheckLeanTests {
    @Test(arguments: Array(UInt8(0) ..< 32))
    func matchesPreviousSchedule(flags: UInt8) throws {
        let binding = try #require(MemberPropertyRecheckScalar(resolve: LeanParser.resolveFeatureSymbol))
        let input = MemberPropertyRecheckInput(
            hasGetter: flags & 1,
            hasInitializer: (flags >> 1) & 1,
            hasDelegate: (flags >> 2) & 1,
            hasBackingField: (flags >> 3) & 1,
            hasNestedClasses: (flags >> 4) & 1
        )
        let accessorRecheck = input.hasGetter == 1 && input.hasInitializer == 0
            && input.hasDelegate == 0 && input.hasBackingField == 0
        let nestedClassRecheck = input.hasNestedClasses == 1 && (input.hasInitializer == 1 || input.hasDelegate == 1)

        let result = try #require(binding.call(input))
        #expect(result.recheck == (accessorRecheck || nestedClassRecheck ? 1 : 0))
    }
}
#endif
