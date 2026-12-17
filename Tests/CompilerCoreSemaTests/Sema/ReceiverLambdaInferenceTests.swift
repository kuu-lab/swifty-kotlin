@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct ReceiverLambdaInferenceTests {
    private let declarations = """
        class Payload { fun marker(): Int = 1 }
        class Box<T>(val value: T) {
            fun <R> transform(f: (T) -> R): R = f(value)
        }
        fun <T, R> Box<T>.convert(f: (T) -> R): R = f(value)
        fun <T, R> Box<Box<T>>.convert(f: (T) -> R): R = f(value.value)
        """

    @Test
    func ignoresExtensionWhoseNestedReceiverDoesNotMatch() throws {
        let source = declarations + "\nfun test(box: Box<Payload>) = box.convert { it.marker() }"
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func declaredMemberSuppliesLambdaInput() throws {
        let source = declarations + "\nfun test(box: Box<Payload>): Int = box.transform { it.marker() }"
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func rejectsIncompatibleLambdaInput() throws {
        let source = declarations + "\nfun test(box: Box<Payload>) = box.convert { value: Int -> value }"
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
    }
}
