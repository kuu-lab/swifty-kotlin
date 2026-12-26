@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ListIteratorSelectedExtensionTests {
    @Test
    func selectedNullableExtensionsRetainOrdinaryCallsAndRealMembersRetainItables() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.collections
            interface ListIterator<out T> : Iterator<T> {
                override fun next(): T
                override fun hasNext(): Boolean
            }
            """,
            """
            package sample
            fun ListIterator<Int>?.next(): String = "next-user"
            fun ListIterator<Int>?.hasNext(): String = "hasNext-user"
            fun userNext(value: ListIterator<Int>?): String = value.next()
            fun userHasNext(value: ListIterator<Int>?): String = value.hasNext()
            fun canonicalNext(value: ListIterator<Int>): Int = value.next()
            fun canonicalHasNext(value: ListIterator<Int>): Boolean = value.hasNext()
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (functionName, memberName) in [("userNext", "next"), ("userHasNext", "hasNext")] {
            let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
            let selected = try #require(sema.symbols.lookup(
                fqName: ["sample", memberName].map(ctx.interner.intern)
            ))
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                return symbol == selected && args.count == 1
            })
            #expect(!function.body.contains {
                if case .virtualCall = $0 { return true }
                return false
            })
        }
        for (functionName, memberName) in [("canonicalNext", "next"), ("canonicalHasNext", "hasNext")] {
            let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
            let owner = try #require(sema.symbols.lookup(
                fqName: ["kotlin", "collections", "Iterator", memberName].map(ctx.interner.intern)
            ))
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                return symbol == owner && args.isEmpty
            })
        }
    }
}
