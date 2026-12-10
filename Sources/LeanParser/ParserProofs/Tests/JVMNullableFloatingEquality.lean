import ParserProofs.JVMNullableFloatingEquality

namespace ParserProofs.Tests.JVMNullableFloatingEquality

open ParserProofs.JVMNullableFloatingEquality

example : decide .equal .floatWrapper .floatWrapper =
    { route := .nullableIEEE, kind := some .float, inverted := false } := by native_decide
example : decide .notEqual .doubleWrapper .primitiveDouble =
    { route := .nullableIEEE, kind := some .double, inverted := true } := by native_decide
example : (decide .equal .otherReference .floatWrapper).route = .fallback := by native_decide
example : (decide .equal .primitiveFloat .primitiveFloat).route = .fallback := by native_decide
example : (decide .nonEquality .floatWrapper .floatWrapper).route = .fallback := by native_decide

end ParserProofs.Tests.JVMNullableFloatingEquality
