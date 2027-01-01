@testable import Runtime
import RuntimeABI
import Testing

extension RuntimeFlowTests {
    @Test func zipAndCombineEmitNothingWhenEitherInputIsEmpty() throws {
        let emitter: @convention(c) (UnsafeMutablePointer<Int>?) -> Int = { thrown in
            kk_flow_emit(0, 7, Int(RuntimeFlowTag.emit.rawValue), thrown)
        }
        let combiner: KKClosureFunctionEntryPoint2 = { _, lhs, rhs, thrown in
            thrown?.pointee = 0
            return lhs + rhs
        }
        let combine = unsafeBitCast(combiner, to: Int.self)
        let values = kk_flow_create(unsafeBitCast(emitter, to: Int.self), 0)
        let empty = kk_flow_emit(values, 0, Int(RuntimeFlowTag.take.rawValue))
        let control = __kk_flow_zip(values, values, combine, 0)
        #expect(runtimeListBox(from: __kk_flow_to_list(control, 0))?.elements == [14])
        for (left, right) in [(empty, values), (values, empty), (empty, empty)] {
            let zipped = __kk_flow_zip(left, right, combine, 0)
            let combined = __kk_flow_combine(left, right, combine, 0)
            for flow in [zipped, combined] {
                let output = try #require(runtimeListBox(from: __kk_flow_to_list(flow, 0)))
                #expect(output.elements.isEmpty)
            }
        }
    }
}
