@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ClassBodyInitOrderTests {
    @Test
    func constructorPropertiesOffsetOnlyBodyPropertyIndices() throws {
        let context = try semaContext(from: """
        class Ordered(val start: Int, step: Int, var end: Int) {
            init { end = start }
            val first = step
            fun read() = first
            class Nested { val nested = 5 }
            val second: Int
            init { second = end + first }
            val third = second
        }

        object Singleton {
            val first = 1
            init {}
            val second = 2
        }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let declarations = try #require(ast.files.first).topLevelDecls
        let classID = try #require(declarations.first)
        let objectID = try #require(declarations.last)
        guard case let .classDecl(classDecl)? = ast.arena.decl(classID),
              case let .objectDecl(objectDecl)? = ast.arena.decl(objectID) else {
            Issue.record("Expected a class followed by a named object")
            return
        }

        #expect(classDecl.memberProperties.count == 5)
        #expect(classDecl.initBlocks.count == 2)
        #expect(classDecl.classBodyInitOrder == [
            .initBlock(0), .property(2), .property(3), .initBlock(1), .property(4),
        ])
        #expect(objectDecl.classBodyInitOrder == [.property(0), .initBlock(0), .property(1)])
    }
}
