@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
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

extension MutableListNamedAddResolutionTests {
    private func declaredZeroArgContext(_ source: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        let declarations = """
        package kotlin.collections
        public external fun <T> MutableList<T>.reverse(): Unit
        public external fun <T> MutableList<T>.removeFirstOrNull(): T?
        public external fun <T> MutableList<T>.removeLastOrNull(): T?
        """
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/ZeroArgFixture.kt",
            contents: Data(declarations.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        return ctx
    }

    @Test func zeroArgExtensionsPreserveLexicalPrecedence() throws {
        let ctx = try declaredZeroArgContext("""
        package probe
        fun MutableList<Int>.reverse(): String = "reverse"
        fun MutableList<Int>.removeFirstOrNull(): String = "firstNull"
        fun MutableList<Int>.removeLastOrNull(): String = "lastNull"
        fun localReverse(xs: MutableList<Int>): String = xs.reverse()
        fun localFirst(xs: MutableList<Int>): String = xs.removeFirstOrNull()
        fun localLast(xs: MutableList<Int>): String = xs.removeLastOrNull()
        """)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        for name in ["reverse", "removeFirstOrNull", "removeLastOrNull"] {
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", name]
            })
        }
    }

    @Test func zeroArgExtensionsBindDeclaredSourceAndKeepSafeCallResults() throws {
        let ctx = try declaredZeroArgContext("""
        fun directReverse(xs: MutableList<Int>) { xs.reverse() }
        fun directFirst(xs: MutableList<Int>): Int? = xs.removeFirstOrNull()
        fun directLast(xs: MutableList<Int>): Int? = xs.removeLastOrNull()
        """)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        for name in ["reverse", "removeFirstOrNull", "removeLastOrNull"] {
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.isSourceBackedSymbol($0.chosenCallee)
                    && sema.symbols.symbol($0.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name]
            })
        }
        let safe = try declaredZeroArgContext("""
        fun safeReverse(xs: MutableList<Int>?): Unit? = xs?.reverse()
        fun safeFirst(xs: MutableList<Int>?): Int? = xs?.removeFirstOrNull()
        fun safeLast(xs: MutableList<Int>?): Int? = xs?.removeLastOrNull()
        """)
        #expect(safe.errorDiagnostics.isEmpty)
    }

    @Test func zeroArgExtensionsRejectUnexpectedArgumentsAndRequireDeclarations() throws {
        let ctx = try declaredZeroArgContext("""
        fun wrongReverse(xs: MutableList<Int>) = xs.reverse(nope = 1)
        fun wrongFirst(xs: MutableList<Int>) = xs.removeFirstOrNull(1)
        fun wrongLast(xs: MutableList<Int>) = xs.removeLastOrNull(nope = 1)
        """)
        #expect(ctx.errorDiagnostics.count == 3)
        _ = try semaContext(from: """
        fun bareReverse(xs: MutableList<Int>) { xs.reverse() }
        fun bareFirst(xs: MutableList<Int>): Int? = xs.removeFirstOrNull()
        fun bareLast(xs: MutableList<Int>): Int? = xs.removeLastOrNull()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)], includeStdlib: false)
    }
}

extension MutableListNamedAddResolutionTests {
    @Test func nullableRemovalExtensionsUseOrdinarySafeLexicalSelection() throws {
        let ctx = try declaredZeroArgContext("""
        package probe
        fun MutableList<Int>.removeFirstOrNull(): String = "first"
        fun MutableList<Int>.removeLastOrNull(): String = "last"
        fun userFirst(xs: MutableList<Int>?): String? = xs?.removeFirstOrNull()
        fun userLast(xs: MutableList<Int>?): String? = xs?.removeLastOrNull()
        fun libraryFirst(xs: MutableList<String>?): String? = xs?.removeFirstOrNull()
        fun libraryLast(xs: MutableList<String>?): String? = xs?.removeLastOrNull()
        """)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var owners: [String: Int] = [:]
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            guard case .safeMemberCall = ast.arena.expr(id) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let owner = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            #expect(signature.parameterTypes.isEmpty && binding.parameterMapping.isEmpty)
            #expect(sema.bindings.exprType(for: id) == sema.types.makeNullable(sema.types.stringType))
            if owner.hasPrefix("probe.") {
                #expect(signature.typeParameterSymbols.isEmpty)
                #expect(signature.returnType == sema.types.stringType)
                #expect(symbol.declSite.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .user)
            } else {
                #expect(owner.hasPrefix("kotlin.collections."))
                #expect(signature.typeParameterSymbols.count == 1)
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            }
            owners[owner, default: 0] += 1
        }
        #expect(owners == [
            "probe.removeFirstOrNull": 1, "probe.removeLastOrNull": 1,
            "kotlin.collections.removeFirstOrNull": 1,
            "kotlin.collections.removeLastOrNull": 1,
        ])
    }

    @Test func nullableRemovalExtensionsRetainBareUserCallsAndAbsentAPIDiagnostics() throws {
        let ctx = try semaContext(from: """
        fun MutableList<Int>.removeFirstOrNull(): String = "first"
        fun MutableList<Int>.removeLastOrNull(): String = "last"
        fun first(xs: MutableList<Int>?): String? = xs?.removeFirstOrNull()
        fun last(xs: MutableList<Int>?): String? = xs?.removeLastOrNull()
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.filter {
            let callee = sema.symbols.symbol($0.chosenCallee)
            return callee?.declSite.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .user
        }.count == 2)
        _ = try semaContext(from: """
        fun first(xs: MutableList<Int>?): Int? = xs?.removeFirstOrNull()
        fun last(xs: MutableList<Int>?): Int? = xs?.removeLastOrNull()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }
}
