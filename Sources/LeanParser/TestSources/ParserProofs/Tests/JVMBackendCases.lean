import ParserProofs.Runtime.JVMDefaultMethodPlanningRuntime
import ParserProofs.Runtime.JVMInnerClasses
import ParserProofs.Runtime.JVMOpcodePlanningRuntime
import ParserProofs.Runtime.JVMBootstrapMethods
import ParserProofs.JVMCodegenPlans
import ParserProofs.Runtime.JVMCodegenPlansRuntime
import ParserProofs.Runtime.JVMCastToInstanceAndValidation

section

/- Original module: JVMDefaultMethodLayout. -/

namespace ParserProofs.Runtime.JVMDefaultMethodLayout

example : (run ⟨31, 33, 31, true, false⟩).markerIndex = 33 := by decide
example : (run ⟨32, 34, 32, true, false⟩).markerIndex = 34 := by decide
example : (run ⟨33, 35, 33, true, false⟩).markerIndex = 36 := by decide
example : (run ⟨33, 35, 33, true, false⟩).parameterStart = 1 := by decide
example : (run ⟨33, 35, 33, true, false⟩).maskStart = 34 := by decide

example : (run ⟨125, 249, 125, true, false⟩).valid = true := by decide
example : (run ⟨125, 250, 125, true, false⟩).valid = false := by decide
example : (run ⟨125, 249, 125, true, true⟩).valid = false := by decide
example : (run ⟨125, 249, 125, false, true⟩).valid = true := by decide

end ParserProofs.Runtime.JVMDefaultMethodLayout

end

section

/- Original module: JVMInnerClasses. -/

namespace ParserProofs.Runtime.JVMInnerClasses

#guard run ⟨#[2, 2, 1, 1, 4, 2, 2, 2, 7, 1, 3, 0], 1, 1, 1, 0, 2⟩ ==
  ⟨.selected, #[3, 4, 7]⟩
#guard run ⟨#[1, 1, 0, 2], 0, 0, 1, 0, 2⟩ == ⟨.needsRows, #[2]⟩
#guard run ⟨#[1, 1, 0, 2], 0, 0, 1, 0, 1⟩ == ⟨.selected, #[]⟩
#guard run ⟨#[1, 1, 0, 2, 2, 0], 0, 0, 1, 2, 1⟩ == ⟨.selected, #[0]⟩
#guard run ⟨#[1, 2, 0], 0, 1, 2, 0, 1⟩ == ⟨.selected, #[]⟩
#guard run ⟨#[1, 1, 0], 0, 0, 1, 0, 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[1, 0, 1, 0], 0, 0, 1, 0, 1⟩ == ⟨.malformed, #[]⟩

end ParserProofs.Runtime.JVMInnerClasses

end

section

/- Original module: JVMBinaryEmission. -/

namespace ParserProofs.Tests.JVMBinaryEmission

open ParserProofs.Runtime.JVMBinaryEmission

example : (run ⟨.divide, .int, true, true, false⟩).emission = .divideUnsigned := by decide
example : (run ⟨.shr, .long, true, true, false⟩).opcode = 0x7d := by decide
example : (run ⟨.shr, .long, false, false, false⟩).opcode = 0x7b := by decide
example : (run ⟨.lessThan, .float, false, false, false⟩).comparisonPrelude = some 0x96 := by decide
example : (run ⟨.greaterThan, .double, false, false, false⟩).comparisonPrelude = some 0x97 := by decide
example : (run ⟨.notEqual, .other, false, false, true⟩).negateEquality = true := by decide

end ParserProofs.Tests.JVMBinaryEmission

end

section

/- Original module: JVMBootstrapMethods. -/

namespace ParserProofs.Runtime.JVMBootstrapMethods

#guard run ⟨#[], 0⟩ == ⟨.encoded, #[0, 0]⟩
#guard run ⟨#[0x1234, 0, 0xffff, 2, 0xabcd, 1], 2⟩ ==
  ⟨.encoded, #[0, 2, 18, 52, 0, 0, 255, 255, 0, 2, 171, 205, 0, 1]⟩
#guard run ⟨#[], 65536⟩ == ⟨.tooManyMethods, #[]⟩
#guard run ⟨#[1, 0, 2, 65536], 2⟩ == ⟨.tooManyArguments, #[]⟩
#guard run ⟨#[1, 1], 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[1, 0, 5], 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[65536, 0], 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[1, 1, 65536], 1⟩ == ⟨.malformed, #[]⟩

end ParserProofs.Runtime.JVMBootstrapMethods

end

section

/- Original module: JVMValueSemantics. -/

set_option warningAsError true

namespace ParserProofs.JVMValueSemantics.Tests

open ParserProofs.JVMValueSemantics

#guard methodOrder.map rank = [0, 1, 2]
#guard (decide .equals false .int false).generate = true
#guard (decide .equals true .int false).generate = false
#guard (decide .hashCode false .float false).order = 1
#guard (decide .toString false .float false).order = 2
#guard equalityPolicy .float = .floatCompare
#guard equalityPolicy .double = .doubleCompare
#guard equalityPolicy .int = .direct
#guard hashPolicy .primitiveArray = .primitiveArray
#guard hashPolicy .objectArray = .objectArray
#guard hashPolicy .uint = .primitiveUnsigned
#guard hashPolicy .long = .primitiveSigned
#guard hashPolicy .string = .objects
#guard renderPolicy .primitiveArray false = .primitiveArray
#guard renderPolicy .objectArray false = .objectArray
#guard renderPolicy .primitiveArray true = .appendObject
#guard renderPolicy .objectArray true = .appendObject
#guard renderPolicy .byte false = .appendInt
#guard renderPolicy .short false = .appendInt
#guard renderPolicy .uint false = .appendObject
#guard renderPolicy .string false = .appendString
#guard renderPolicy .reference false = .appendObject

open ParserProofs.Runtime.JVMValueSemantics

#guard (run ⟨0, 0, 2, 0⟩).generate = 1
#guard (run ⟨0, 1, 2, 0⟩).generate = 0
#guard (run ⟨0, 0, 2, 0⟩).signature = 252
#guard (run ⟨1, 0, 2, 0⟩).signature = 65
#guard (run ⟨2, 0, 2, 0⟩).signature = 66
#guard (run ⟨0, 0, 4, 0⟩).policy = 2
#guard (run ⟨0, 0, 5, 0⟩).policy = 3
#guard (run ⟨1, 0, 14, 1⟩).policy = 1
#guard (run ⟨2, 0, 14, 1⟩).policy = 10
#guard (run ⟨1, 0, 15, 0⟩).policy = 2
#guard (run ⟨2, 0, 15, 0⟩).policy = 2
#guard (run ⟨1, 0, 9, 0⟩).policy = 4
#guard (run ⟨2, 0, 9, 0⟩).policy = 10
#guard (run ⟨2, 0, 6, 0⟩).policy = 4
#guard (run ⟨2, 0, 13, 0⟩).policy = 9

end ParserProofs.JVMValueSemantics.Tests

end

section

/- Original module: JVMArrayElement. -/

namespace ParserProofs.Tests.JVMArrayElement

open ParserProofs.Runtime.JVMArrayElement

example : classify "[B".toUTF8 = .byte := by decide
example : classify "[Z".toUTF8 = .boolean := by decide
example : classify "[[I".toUTF8 = .nested := by decide
example : classify "[L漢字;".toUTF8 = .object := by decide
example : classify "[Ljava/lang/String".toUTF8 = .unsupported := by decide
example : classify "I".toUTF8 = .notArray := by decide
example : (ParserProofs.Runtime.JVMArrayOpcode.run ⟨.byteOrBoolean, true⟩).opcode = 0x54 := by decide

end ParserProofs.Tests.JVMArrayElement

end

section

/- Original module: JVMVarargElement. -/

namespace ParserProofs.Tests.JVMVarargElement

open ParserProofs.JVMVarargElement

example : selectAction ⟨true, true, true, true, true⟩ .changed = .specialized := by decide
example : selectAction ⟨true, true, true, true, true⟩ .unchanged = .erased := by decide
example : selectAction ⟨true, true, true, true, true⟩ .unknown = .needsSubstitution := by decide
example : selectAction ⟨false, true, true, true, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, false, true, true, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, true, false, true, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, true, true, false, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, true, true, true, false⟩ .unknown = .erased := by decide

example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .changed⟩).action = .specialized := by native_decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .unchanged⟩).action = .erased := by native_decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .unknown⟩).action = .needsSubstitution := by native_decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, false, true, true, true, .unknown⟩).action = .erased := by native_decide

example : spreadNeedsCopy true .reference = true := by native_decide
example : spreadNeedsCopy true .primitive = false := by native_decide
example : spreadNeedsCopy false .reference = false := by native_decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := true, componentIsReference := true }).copyArray = true := by native_decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := true, componentIsReference := false }).copyArray = false := by native_decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := false, componentIsReference := true }).copyArray = false := by native_decide

end ParserProofs.Tests.JVMVarargElement

end
