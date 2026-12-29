@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AnnotatedAnonymousFunctionInputInferenceTests {
    @Test(arguments: [
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x: P) {}, 1)
        }
        """,
        """
        fun <P> make(r: (P, P) -> Unit, p: P) {
            make(fun(x: P, y) {}, 1)
        }
        """,
    ])
    func annotatedInputConstrainsRecursiveCall(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-TYPE-0001")])
    }

    @Test(arguments: [
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x: P) {}, p)
        }
        """,
        """
        fun <P> make(r: (P, P) -> Unit, p: P) {
            make(fun(x: P, y) {}, p)
        }
        """,
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x: Int) {}, 1)
        }
        """,
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x) {}, 1)
        }
        """,
    ])
    func applicableAnonymousFunctionInputsRemainValid(source: String) throws {
        _ = try semaContext(from: source)
    }
}
