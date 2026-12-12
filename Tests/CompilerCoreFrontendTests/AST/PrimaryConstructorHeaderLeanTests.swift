#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimaryConstructorHeaderLeanTests {
    @Test
    func annotationArgumentsSplitAtTopLevelAndFoldStringConcatenation() throws {
        let (ast, context) = try buildASTModule(from: #"""
        class C @Ctor("a" + "b", xs = [1, 2], nested = Call(3, 4)) private constructor()
        """#, includeStdlib: false)
        let decl = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))

        #expect(context.diagnostics.diagnostics.isEmpty)
        #expect(decl.primaryConstructorAnnotations.map(\.arguments) == [
            [#""\u0061\u0062""#, "xs=[1,2]", "nested=Call(3,4)"],
        ])
    }
}
#endif
