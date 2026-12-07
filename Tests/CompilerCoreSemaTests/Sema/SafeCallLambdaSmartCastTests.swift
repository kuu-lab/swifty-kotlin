#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SafeCallLambdaSmartCastTests {
    // `recv?.call { ... }` evaluates its arguments only when the receiver is
    // non-null, so a stable receiver reference narrows while the arguments are
    // checked (`x?.let { x.length }`). The narrowing is scoped to the call.
    @Test(arguments: [
        "name?.let { name.length }",
        "name?.also { name.length }",
        "name?.let { run { name.length } }",
        "name?.let { m[name] }",
        "name?.let { i -> m[name]; i.length }"
    ])
    func narrowsNullableValueParameterInsideArguments(body: String) throws {
        let ctx = try semaContext(from: """
        fun test(name: String?, m: Map<String, Int>) {
            \(body)
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsNullableLocalValInsideArguments() throws {
        let ctx = try semaContext(from: """
        fun test(flag: Boolean) {
            val name: String? = if (flag) "yes" else null
            name?.let { name.length }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsMemberPropertyInsideArguments() throws {
        let ctx = try semaContext(from: """
        class Holder(val name: String?) {
            fun test() {
                name?.let { name.length }
                name?.let { this.name.length }
            }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsMemberPropertyChainInsideArguments() throws {
        let ctx = try semaContext(from: """
        class Inner(val x: String?)
        class Outer(val inner: Inner)
        fun test(outer: Outer) {
            outer.inner.x?.let { outer.inner.x.length }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsForNonInlineCalleeArguments() throws {
        let ctx = try semaContext(from: """
        class Box(val v: String) { fun apply2(block: (String) -> Int): Int = block(v) }
        fun test(box: Box?) {
            box?.apply2 { box.v.length }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsCapturedWriteVarWhenWritesPreserveType() throws {
        let ctx = try semaContext(from: """
        fun test() {
            var name: String? = "x"
            val write = { name = "y" }
            name?.let { name.length }
            write()
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsVarReassignedAfterCall() throws {
        let ctx = try semaContext(from: """
        fun test() {
            var name: String? = "x"
            name?.let { name.length }
            name = null
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // Mutable member properties are never stable.
        """
        class Holder(var name: String?) {
            fun test() { name?.let { name.length } }
        }
        """,
        // A custom getter can observe different values between reads.
        """
        class Holder { val name: String? get() = "x"
            fun test() { name?.let { name.length } } }
        """,
        // An open property can be overridden with a mutable getter.
        """
        open class Holder { open val name: String? = "x"
            fun test() { name?.let { name.length } } }
        """,
        // The narrowing is scoped to the call: the receiver may still be
        // null afterwards.
        """
        fun test(name: String?) {
            name?.let { name.length }
            name.length
        }
        """,
        // A write inside the same argument invalidates the narrowing.
        """
        fun test() {
            var name: String? = "x"
            name?.let { name = null; name.length }
        }
        """,
        // A deferred write that can restore null makes the var unstable.
        """
        fun test() {
            var name: String? = "x"
            val write = { name = null }
            name?.let { name.length }
        }
        """,
        // Same through a local function.
        """
        fun test() {
            var name: String? = "x"
            fun write() { name = null }
            name?.let { name.length }
        }
        """
    ])
    func rejectsUnstableOrEscapedNarrowing(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0026", in: ctx)
    }

    // KUU-4344: `(x as? T)?.call { ... }` evaluates its arguments only when
    // the safe cast produced a non-null value, so a stable cast operand
    // narrows to the non-null target type while they are checked — the same
    // scoping as the `?.` receiver narrowing above.
    @Test(arguments: [
        "(x as? String)?.let { x.length }",
        "(x as? String)?.also { x.length }",
        "(x as? String)?.let { run { x.length } }",
        "(x as? Int)?.let { x + 1 }",
        "(x as? List<String>)?.let { x.size }"
    ])
    func narrowsSafeCastOperandInsideArguments(body: String) throws {
        let ctx = try semaContext(from: """
        fun test(x: Any?) {
            \(body)
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsSafeCastOperandOnMemberChain() throws {
        let ctx = try semaContext(from: """
        class Wrap(val v: Any?)
        fun test(w: Wrap) {
            (w.v as? String)?.let { w.v.length }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsSafeCastOperandOnLocalVal() throws {
        let ctx = try semaContext(from: """
        fun test(flag: Boolean) {
            val x: Any? = if (flag) "yes" else 1
            (x as? String)?.let { x.length }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // The narrowing is scoped to the call: the cast may have failed, so
        // the operand keeps its declared type afterwards.
        ("""
        fun test(x: Any?) {
            (x as? String)?.let { x.length }
            x.length
        }
        """, "KSWIFTK-SEMA-0024"),
        // A write inside the same argument invalidates the narrowing.
        ("""
        fun test() {
            var x: Any? = "x"
            (x as? String)?.let { x = null; x.length }
        }
        """, "KSWIFTK-SEMA-0026"),
        // A deferred write that can restore null makes the var unstable.
        ("""
        fun test() {
            var x: Any? = "x"
            val write = { x = null }
            (x as? String)?.let { x.length }
        }
        """, "KSWIFTK-SEMA-0024"),
        // Mutable member properties are never stable.
        ("""
        class Wrap(var v: Any?)
        fun test(w: Wrap) {
            (w.v as? String)?.let { w.v.length }
        }
        """, "KSWIFTK-SEMA-0024")
    ])
    func rejectsEscapedOrUnstableSafeCastOperandNarrowing(source: String, code: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        assertHasDiagnostic(code, in: ctx)
    }
}
#endif
