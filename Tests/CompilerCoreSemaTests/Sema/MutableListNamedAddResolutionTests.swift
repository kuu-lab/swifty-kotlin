@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableListNamedAddResolutionTests {
    @Test
    func rejectsUnknownLabelForDeclaredElementAdd() throws {
        _ = try semaContext(from: """
        fun invalid(list: MutableList<String>): Boolean = list.add(wrong = "x")
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test
    func keepsDeclaredLabelAndUserMemberLabel() throws {
        let ctx = try semaContext(from: """
        abstract class UserList : MutableList<String?> {
            override fun add(item: String?): Boolean = item == null
        }

        fun onDeclaration(list: MutableList<String?>): Boolean = list.add(element = null)
        fun onOverride(list: UserList): Boolean = list.add(item = null)
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callees = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .memberCall(_, name, _, _, _) = expression {
                return ctx.interner.resolve(name) == "add"
            }
            return false
        }.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        let owners = callees.compactMap { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) }
        #expect(owners.contains(["kotlin", "collections", "MutableList", "add"]))
        #expect(owners.contains(["UserList", "add"]))
    }

    @Test
    func keepsProjectionDiagnostics() throws {
        _ = try semaContext(from: """
        fun addProjected(list: MutableList<out CharSequence>): Boolean = list.add(element = "x")
        """, expecting: [.error("KSWIFTK-SEMA-VAR-OUT", containing: "add")], includeStdlib: true)
    }
}
