#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test(arguments: [
        (".other", true),
        ("?.other", true),
        ("?: 2", true),
        ("&& other", true),
        ("|| other", true),
        ("as Any", true),
        ("+ 2", false),
        ("- 2", false),
    ])
    func leadingNewlineContinuationInPropertyTail(suffix: String, continues: Bool) throws {
        let firstLine = "val sample = 1"
        let source = firstLine + "\n" + suffix
        let parsed = parse(source)
        let property = try #require(parsed.arena.nodes.first { $0.kind == .propertyDecl })

        #expect(property.range.end.offset == (continues ? source.utf8.count : firstLine.utf8.count))
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }

}
#endif
