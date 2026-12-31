@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeBuiltinMixedComparisonTests {
    @Test func integralReceiversCompareToFloatingSpecialValues() throws {
        for receiverType in [RuntimeTypeTokenEncoding.intBase, RuntimeTypeTokenEncoding.longBase] {
            let receiverClass = __kk_kclass_create(Int(receiverType), 0)
            let receiver = receiverType == RuntimeTypeTokenEncoding.intBase ? kk_box_int(0) : kk_box_long(0)
            let functions = try #require(runtimeListBox(from: __kk_kclass_member_functions(receiverClass))?.elements)
            for operandType in [RuntimeTypeTokenEncoding.floatBase, RuntimeTypeTokenEncoding.doubleBase] {
                let operandClass = __kk_kclass_create(Int(operandType), 0)
                let compare = try #require(functions.first { function in
                    guard runtimeStringFromRaw(__kk_kcallable_get_name(function)) == "compareTo",
                          let parameters = runtimeListBox(from: __kk_kcallable_get_metadata(function, 0))?.elements,
                          parameters.count == 2 else { return false }
                    return __kk_ktype_classifier(__kk_kparameter_get_type(parameters[1])) == operandClass
                })
                for (value, expected) in [(Double.nan, -1), (-0.0, 1), (0.0, 0), (-1.0, 1), (1.0, -1)] {
                    let operand = operandType == RuntimeTypeTokenEncoding.floatBase
                        ? kk_box_float(kk_float_to_bits(Float(value)))
                        : kk_box_double_nonnull(kk_double_to_bits(value))
                    let arguments = registerRuntimeObject(RuntimeListBox(elements: [receiver, operand]))
                    var thrown = 0
                    let result = __kk_kcallable_call(compare, arguments, &thrown)
                    #expect(thrown == 0)
                    #expect(kk_unbox_int(result) == expected)
                }
            }
        }
    }
}
