@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct OrdinaryAnyMemberScopeTests {
    @Test
    func primitiveAndAnyMembersUseSelectedDeclarations() throws {
        let ctx = try semaContext(from: """
        fun probe(x: Int, a: Any, safe: Int?) {
            val a1: String = x.toString()
            val a2: Int = x.hashCode()
            val a3: Boolean = x.equals(other = null)
            val b1: String = a.toString()
            val b2: Int = a.hashCode()
            val b3: Boolean = a.equals(other = null)
            val c1: String? = safe?.toString()
            val c2: Int? = safe?.hashCode()
            val c3: Boolean? = safe?.equals(other = null)
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            if case .memberCall = expr { return true }
            if case .safeMemberCall = expr { return true }
            return false
        }
        #expect(calls.count == 9)
        let any = try #require(sema.types.anyClassSymbol)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == any)
        }
    }

    @Test
    func nullableUserExtensionsKeepOrdinaryScopePrecedence() throws {
        _ = try semaContext(from: """
        fun Any?.hashCode(): String = "nullable-hash"
        fun Any?.equals(other: Any?): String = "nullable-equals"
        fun Any?.toString(): String = "nullable-string"
        fun probe(value: Any?) {
            val a: String = value.toString()
            val b: String = value.hashCode()
            val c: String = value.equals(null)
        }
        """, includeStdlib: false)
    }

    @Test
    func genericAndNothingSafeCallsRemainApplicable() throws {
        _ = try semaContext(from: """
        fun <T> probe(value: T, bottom: Nothing?) {
            val a: String? = value?.toString()
            val b: Int? = value?.hashCode()
            val c: Boolean? = value?.equals(null)
            val d: String? = bottom?.toString()
            val e: String = value.toString()
            val f: Int = value.hashCode()
        }
        fun <T : Any> bounded(value: T) {
            val a: String = value.toString()
            val b: Int = value.hashCode()
            val c: Boolean = value.equals(null)
        }
        """, includeStdlib: false)
    }

    @Test
    func unconstrainedTypeParameterDoesNotGainNonNullEquals() throws {
        let ctx = try semaContext(from: """
        fun <T> probe(value: T): Boolean = value.equals(null)
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

}
