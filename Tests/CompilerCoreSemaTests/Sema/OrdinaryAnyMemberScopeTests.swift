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
    func nullableGenericUsesLexicalExtensionWithoutLosingNonNullMember() throws {
        let ctx = try semaContext(from: """
        fun Any?.hashCode(): String = "lexical"
        fun Any?.equals(other: Any?): String = "equal"
        fun Any?.toString(): String = "string"
        fun <T> nullable(value: T) {
            val a: String = value.hashCode()
            val b: String = value.equals(null)
            val c: String = value.toString()
            val d: Int? = value?.hashCode()
        }
        fun <T : Any> nonNull(value: T) {
            val a: Int = value.hashCode()
            val b: Boolean = value.equals(null)
            val c: String = value.toString()
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let local = Set(["hashCode", "equals", "toString"].flatMap {
            sema.symbols.lookupAll(fqName: [ctx.interner.intern($0)])
        })
        #expect(local.count == 3)
        let selected = sema.bindings.callBindings.values.map(\.chosenCallee)
        #expect(selected.filter { local.contains($0) }.count == 3)
        let any = try #require(sema.types.anyClassSymbol)
        #expect(selected.filter { sema.symbols.parentSymbol(for: $0) == any }.count == 4)
    }

    @Test
    func nullableAnyUsesActualSourceExtensionsAndGenuineMembers() throws {
        let ctx = makeContextFromSource("""
        fun nullable(value: Any?, text: String?) {
            val a: String = value.toString()
            val b: Int = value.hashCode()
            val c: String = text.toString()
            val d: Int = text.hashCode()
            val e: Int? = value?.hashCode()
        }
        fun <T> generic(value: T) {
            val a: String = value.toString()
            val b: Int = value.hashCode()
        }
        fun <T : Any> bounded(value: T): Int = value.hashCode()
        """, includeStdlib: false)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/NullableAny.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let actual = Set(["toString", "hashCode"].flatMap {
            sema.symbols.lookupAll(fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern($0)])
        })
        #expect(actual.count == 2)
        let selected = sema.bindings.callBindings.values.map(\.chosenCallee)
        #expect(selected.filter { actual.contains($0) }.count == 6)
        let any = try #require(sema.types.anyClassSymbol)
        #expect(selected.filter { sema.symbols.parentSymbol(for: $0) == any }.count == 4)
    }

    @Test
    func nullableAnyBarePropertyAccessRequiresFunctionInvocation() throws {
        let ctx = try semaContext(from: """
        fun hash(value: Any?): Int = value.hashCode
        fun string(value: String?): String = value.toString
        """, expecting: [.error(count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func nullableAnyBareExplicitInvocationsRetainCompatibility() throws {
        _ = try semaContext(from: """
        fun directHash(value: Any?): Int = value.hashCode()
        fun directString(value: String?): String = value.toString()
        fun <T> genericHash(value: T): Int = value.hashCode()
        fun <T> genericString(value: T): String = value.toString()
        fun nullHash(): Int = null.hashCode()
        fun nullString(): String = null.toString()
        """, includeStdlib: false)
        _ = try semaContext(from: """
        fun Any?.hashCode(marker: Int = 7): String = "default"
        fun String?.toString(vararg marker: Int): String = "vararg"
        fun hash(value: Any?): String = value.hashCode()
        fun string(value: String?): String = value.toString()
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
