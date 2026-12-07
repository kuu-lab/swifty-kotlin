@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ContinuationSourceContractTests {
    @Test
    func sourceContractUsesDefaultResumeWithImplementation() throws {
        let source = """
        import kotlin.coroutines.*
        class Missing : Continuation<Int> {
            override val context = EmptyCoroutineContext
        }
        """
        let ctx = try semaContext(from: [source])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceContractAcceptsBothMembersAndResumeExtensions() throws {
        let source = """
        import kotlin.coroutines.*
        class Complete : Continuation<Int> {
            override val context = EmptyCoroutineContext
            override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
        }
        fun probe(continuation: Continuation<Int>) {
            continuation.resume(7)
            continuation.resumeWithException(IllegalStateException("failed"))
        }
        """
        let ctx = try semaContext(from: [source])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
