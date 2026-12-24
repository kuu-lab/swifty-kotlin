#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct ProjectedMemberExtensionResolutionTests {
    @Test func projectionBlockedMemberDoesNotHideLexicalExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            fun put(value: T): Int = 1
        }
        fun Holder<out String>.put(value: String): Boolean = true
        fun Holder<*>.put(value: Int): Char = 'x'
        fun projected(holder: Holder<out String>): Boolean = holder.put("extension")
        fun starred(holder: Holder<*>): Char = holder.put(42)
        fun invariant(holder: Holder<String>): Int = holder.put("member")
        fun contravariant(holder: Holder<in String>): Int = holder.put("member")
        fun safe(holder: Holder<out String>?): Boolean? = holder?.put("extension")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func projectedInputStillRequiresAnApplicableExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            fun put(value: T): Int = 1
        }
        fun Holder<out String>.put(value: String): Boolean = true
        fun rejected(holder: Holder<out Int>): Int = holder.put(42)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif
