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
