@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct TestFailureReflectionTests {
    @Test
    func semaModuleExposesNoChildrenToFailureReflection() throws {
        let ctx = try semaContext(from: "class Probe", includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(Mirror(reflecting: sema).children.isEmpty)
        #expect(String(reflecting: sema) == "SemaModule")
        #expect(Mirror(reflecting: ctx).children.isEmpty)
    }
}
