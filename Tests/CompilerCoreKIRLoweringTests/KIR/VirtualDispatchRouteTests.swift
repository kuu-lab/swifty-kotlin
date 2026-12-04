#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct VirtualDispatchRouteTests {
    @Test(arguments: ["Job", "Deferred<Int>"])
    func opaqueCoroutineCompletionUsesDirectCall(receiverType: String) throws {
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.*

        fun registerCompletion(job: \(receiverType), handler: (Throwable?) -> Unit) =
            job.invokeOnCompletion(handler)
        """)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "registerCompletion", in: module, interner: ctx.interner)

        #expect(extractCallees(from: body, interner: ctx.interner).contains("invokeOnCompletion"))
        #expect(extractVirtualCallees(from: body, interner: ctx.interner).isEmpty)
    }

    @Test func nominalCallsKeepVtableAndInterfaceCallsKeepDynamicItable() throws {
        let ctx = try kirContext(from: """
        open class Base {
            private fun hidden() = 1
            fun callHidden() = hidden()
            open fun member() = 2
        }

        class Derived : Base() {
            override fun member() = 3
        }

        interface Contract {
            fun member(): Int
        }

        fun throughBase(value: Base) = value.member()
        fun throughContract(value: Contract) = value.member()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let classBody = try findKIRFunctionBody(named: "throughBase", in: module, interner: ctx.interner)
        let interfaceBody = try findKIRFunctionBody(named: "throughContract", in: module, interner: ctx.interner)
        let privateBody = try findKIRFunctionBody(named: "callHidden", in: module, interner: ctx.interner)

        #expect(classBody.contains {
            if case .virtualCall(_, _, _, _, _, _, _, .vtable) = $0 { return true }
            return false
        })
        #expect(interfaceBody.contains {
            if case .virtualCall(_, _, _, _, _, _, _, .itableDynamic) = $0 { return true }
            return false
        })
        #expect(extractCallees(from: privateBody, interner: ctx.interner).contains("hidden"))
        #expect(extractVirtualCallees(from: privateBody, interner: ctx.interner).isEmpty)
    }
}
#endif
