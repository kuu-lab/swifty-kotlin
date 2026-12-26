@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionDeclarationIdentityTests {
    @Test(arguments: ["Collection", "MutableCollection"], ["count", "toList"])
    func missingMemberOnUnrelatedCollectionIsNotInvented(owner: String, member: String) throws {
        _ = try semaContext(from: """
        package shadows
        class \(owner)<T>(val item: T)
        fun invalid(s: \(owner)<Int>) = s.\(member)()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: member)], includeStdlib: false)
    }

    @Test(arguments: ["Collection", "MutableCollection"])
    func unrelatedCollectionUsesDeclaredMembers(owner: String) throws {
        let ctx = try semaContext(from: """
        package shadows
        class \(owner)<T>(val item: T) {
            fun count(): String = "own-count"
            fun toList(): String = "own-list"
        }
        fun ownCount(s: \(owner)<Int>): String = s.count()
        fun ownList(s: \(owner)<Int>): String = s.toList()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["shadows", owner, member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
            })
        }
    }

    @Test
    func canonicalCollectionRetainsBundledOperations() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Collection<T>(val item: T)
        class MutableCollection<T>(val item: T)
        fun genuineCount(s: kotlin.collections.Collection<Int>): Int = s.count()
        fun genuineList(s: kotlin.collections.MutableCollection<Int>): List<Int> = s.toList()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["kotlin", "collections", member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
                    && sema.symbols.isSourceBackedSymbol($0.chosenCallee)
            })
        }
    }
}

@Suite
struct IterableDeclarationIdentityTests {
    @Test(arguments: ["count", "toList"])
    func missingMemberOnUnrelatedIterableIsNotInvented(member: String) throws {
        _ = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T)
        fun invalid(s: Iterable<Int>) = s.\(member)()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: member)], includeStdlib: false)
    }

    @Test
    func unrelatedIterableUsesDeclaredMembers() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T) {
            fun count(): String = "own-count"
            fun toList(): String = "own-list"
        }
        fun ownCount(s: Iterable<Int>): String = s.count()
        fun ownList(s: Iterable<Int>): String = s.toList()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["shadows", "Iterable", member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
            })
        }
    }

    @Test
    func canonicalIterableRetainsBundledOperations() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T)
        fun genuineCount(s: kotlin.collections.Iterable<Int>): Int = s.count()
        fun genuineList(s: kotlin.collections.Iterable<Int>): List<Int> = s.toList()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["kotlin", "collections", member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
                    && sema.symbols.isSourceBackedSymbol($0.chosenCallee)
            })
        }
    }
}

@Suite
struct CollectionFactoryExpectedDeclarationTests {
    @Test
    func sourceFactoriesCannotAdoptUnrelatedGenericResultType() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Box<T>(val item:T)
        class Two<K,V>(val key:K,val value:V)
        fun a(): Box<Int> = listOfNotNull(1)
        fun b(): Box<Int> = listOfNotNull(1, 2)
        fun c(): Two<Int,String> = mutableMapOf(1 to "s")
        fun d(): Two<Int,String> = hashMapOf(1 to "s")
        fun e(): Two<Int,String> = linkedMapOf(1 to "s")
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0469").count == 5)
    }

    @Test
    func sourceFactoriesCanAdoptCompatibleCollectionResultTypes() throws {
        let ctx = try semaContext(from: """
        package shadows
        fun a(): List<Int> = listOfNotNull(1)
        fun b(): Collection<Int> = listOfNotNull(1, null, 2)
        fun c(): Iterable<Int> = listOfNotNull(3)
        fun d(): MutableMap<Int,String> = mutableMapOf(1 to "s")
        fun e(): HashMap<Int,String> = hashMapOf(2 to "t")
        fun f(): LinkedHashMap<Int,String> = linkedMapOf(3 to "u")
        fun g(): Map<Int,String> = mutableMapOf(4 to "v")
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let factories = Set(["listOfNotNull", "mutableMapOf", "hashMapOf", "linkedMapOf"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case let .call(callee, _, _, range) = ast.arena.exprs[index],
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  factories.contains(name),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 7)
        for call in calls {
            let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(selected))
            #expect(symbol.fqName.starts(with: ["kotlin", "collections"].map(ctx.interner.intern)))
            #expect(sema.symbols.isSourceBackedSymbol(selected))
        }
    }
}
