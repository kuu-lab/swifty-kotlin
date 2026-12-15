@testable import CompilerCore
import Testing

@Suite
struct KlibFunctionTypeShapeLeanParityTests {
    @Test
    func validShapesDecodeThroughLean() {
        let function = KlibFunctionTypeShape(classifierName: "kotlin.Function255")
        #expect(function?.arity == 255)
        #expect(function?.isSuspend == false)
        let suspend = KlibFunctionTypeShape(classifierName: "kotlin.coroutines.SuspendFunction1")
        #expect(suspend?.arity == 1)
        #expect(suspend?.isSuspend == true)
    }

    @Test
    func nonASCIIDigitShapeIsRejected() {
        #expect(KlibFunctionTypeShape(classifierName: "kotlin.Function١") == nil)
    }
}
