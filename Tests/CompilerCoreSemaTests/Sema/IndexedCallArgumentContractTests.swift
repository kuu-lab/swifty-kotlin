@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IndexedCallArgumentContractTests {
    @Test
    func mixedSignedAndUnsignedIndicesBindGetSetAndCompoundSet() throws {
        let ctx = try semaContext(from: """
        class Slots {
            operator fun get(row: Long, column: UInt): Int = 1
            operator fun get(row: String, column: UInt): String = ""
            operator fun set(row: Long, column: UInt, value: Int) {}
            operator fun set(row: String, column: UInt, value: String) {}
        }
        fun probe(slots: Slots) {
            val read: Int = slots[1, 2u]
            slots[3, 4u] = read
            slots[5, 6u] += 7
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("Slots"))
        let indexTypes = [sema.types.longType, sema.types.uintType]

        func check(_ binding: CallBinding, name: String, setter: Bool) throws {
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
            #expect(sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern(name))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes == (setter ? indexTypes + [sema.types.intType] : indexTypes))
            #expect(binding.parameterMapping == (setter ? [0: 0, 1: 1, 2: 2] : [0: 0, 1: 1]))
        }

        let probe = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).first { decl in
            guard case let .funDecl(function) = ast.arena.decl(decl) else { return false }
            return function.name == ctx.interner.intern("probe")
        })
        guard case let .funDecl(function) = ast.arena.decl(probe),
              case let .block(statements, _) = function.body,
              statements.count == 3,
              case let .localDecl(_, _, _, read?, _, _, _) = ast.arena.expr(statements[0]),
              case .indexedAccess = ast.arena.expr(read),
              case .indexedAssign = ast.arena.expr(statements[1]),
              case .indexedCompoundAssign = ast.arena.expr(statements[2])
        else {
            Issue.record("Expected the read initializer, indexed assignment and indexed compound assignment")
            return
        }
        // Assignment parsing also retains the pre-rewrite indexed-access
        // nodes in the arena. Only the function's reachable expressions are
        // executable calls and must carry the bindings checked below.
        var reads = 0
        var writes = 0
        var updates = 0
        for id in [read, statements[1], statements[2]] {
            let expr = try #require(ast.arena.expr(id))
            switch expr {
            case .indexedAccess:
                try check(#require(sema.bindings.callBinding(for: id)), name: "get", setter: false)
                reads += 1
            case .indexedAssign:
                try check(#require(sema.bindings.callBinding(for: id)), name: "set", setter: true)
                writes += 1
            case .indexedCompoundAssign:
                try check(#require(sema.bindings.callBinding(for: id)), name: "get", setter: false)
                let update = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: id))
                try check(update.setCall, name: "set", setter: true)
                updates += 1
            default:
                break
            }
        }
        #expect(reads == 1)
        #expect(writes == 1)
        #expect(updates == 1)
    }
}
