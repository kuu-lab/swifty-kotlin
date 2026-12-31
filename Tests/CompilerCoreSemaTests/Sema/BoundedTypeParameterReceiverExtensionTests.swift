#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BoundedTypeParameterReceiverExtensionTests {
    private let hierarchy = """
    open class Base<E>
    open class Sub<E> : Base<E>()
    """

    @Test
    func genericSupertypeExtensionsAcceptBoundedTypeParameterReceivers() throws {
        let source = """
        \(hierarchy)
        fun <E> Base<E>.noArg(): Int = 1
        fun <E> Base<E>.both(): Int = 1
        fun <E> Sub<E>.both(): String = ""
        fun <T : Sub<Int>> direct(xs: T) { val r: Int = xs.noArg() }
        fun <T : Sub<Int>?> smartCast(xs: T) { if (xs != null) { val r: Int = xs.noArg() } }
        fun <T : Sub<Int>> moreSpecific(xs: T) { val r: String = xs.both() }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [
        "fun Base<Int>.rejected(): Int = 1",
        "class Holder<E>\nfun <E> Base<Holder<E>>.rejected(): Int = 1",
    ])
    func mismatchedTypeArgumentsStayRejected(declaration: String) throws {
        let source = """
        \(hierarchy)
        \(declaration)
        fun <T : Sub<String>> use(xs: T) { xs.rejected() }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }
}
#endif
