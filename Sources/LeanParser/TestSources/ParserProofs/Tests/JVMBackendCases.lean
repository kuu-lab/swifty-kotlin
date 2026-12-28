import ParserProofs.Runtime.JVMDefaultMethodPlanningRuntime
import ParserProofs.Runtime.JVMInnerClasses
import ParserProofs.Runtime.JVMAnnotationToSignature
import ParserProofs.Runtime.JVMClassfileAndCodegenRuntime
import ParserProofs.JVMCodegenPlans
import ParserProofs.Runtime.JVMCodegenPlansRuntime
import ParserProofs.Runtime.JVMCastToClasspath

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

-- All source metadata fields, including the shared constants.
#guard ParserProofs.JVMValueSemantics.signature .equals =
  ⟨.boolean, true, true, true, true, true, true, 0x11⟩
#guard ParserProofs.JVMValueSemantics.signature .hashCode =
  ⟨.int, false, false, false, false, true, false, 0x11⟩
#guard ParserProofs.JVMValueSemantics.signature .toString =
  ⟨.string, false, false, false, false, true, false, 0x11⟩

private def signatureWire (method existing : UInt8) : UInt8 × UInt8 × UInt8 × UInt8 × UInt16 :=
  let result := ParserProofs.Runtime.JVMValueSemantics.run ⟨method, existing, 2, 0⟩
  (result.generate, result.order, result.signature, result.policy, result.access)

#guard signatureWire 0 0 == (1, 0, 252, 1, 0x11)
#guard signatureWire 1 0 == (1, 1, 65, 3, 0x11)
#guard signatureWire 2 0 == (1, 2, 66, 4, 0x11)
#guard signatureWire 255 255 == (0, 2, 66, 4, 0x11)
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
    ⟨true, true, true, true, true, .changed⟩).action = .specialized := by decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .unchanged⟩).action = .erased := by decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .unknown⟩).action = .needsSubstitution := by decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, false, true, true, true, .unknown⟩).action = .erased := by decide

example : spreadNeedsCopy true .reference = true := by decide
example : spreadNeedsCopy true .primitive = false := by decide
example : spreadNeedsCopy false .reference = false := by decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := true, componentIsReference := true }).copyArray = true := by decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := true, componentIsReference := false }).copyArray = false := by decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := false, componentIsReference := true }).copyArray = false := by decide

end ParserProofs.Tests.JVMVarargElement

end

section

/-! ## JVMClasspathDefault -/

namespace ParserProofs.Runtime.JVMClasspathDefault

private def member : ScanInput := ⟨"fBoxIJV".toUTF8, 1, 3, 2, 2, 1, 1, false, false, false, true⟩
#guard (run member).signature == "f$default(LBox;IJILjava/lang/Object;)V".toUTF8.data.map UInt8.toUInt64
#guard (run { member with isStatic := true }).signature ==
  "f$default(IJILjava/lang/Object;)V".toUTF8.data.map UInt8.toUInt64
#guard (run { member with isSuspend := true }).signature.isEmpty
#guard (run { member with hasContext := true }).signature.isEmpty
#guard (run { member with hasDefault := false }).signature.isEmpty
#guard (run { member with leadingCount := 0 }).signature.isEmpty
#guard (run { member with parameterSize := 20 }).signature.isEmpty
private def suspendExtension : ScanInput :=
  ⟨"fBoxLjava/lang/String;JLkotlin/coroutines/Continuation;Ljava/lang/Object;".toUTF8,
    1, 3, ("Ljava/lang/String;JLkotlin/coroutines/Continuation;".toUTF8).size.toUInt64,
    3, 1, 1, true, true, false, true⟩
#guard (run suspendExtension).signature ==
  "f$default(Ljava/lang/String;JLkotlin/coroutines/Continuation;ILjava/lang/Object;)Ljava/lang/Object;".toUTF8.data.map UInt8.toUInt64
#guard (run { suspendExtension with isStatic := false }).signature.isEmpty
#guard (run { suspendExtension with valueCount := 2 }).signature.isEmpty
#guard (run { suspendExtension with parameterSize := suspendExtension.parameterSize - 1 }).signature.isEmpty
#guard (JVMClasspathDefaultMatch.run ⟨⟨#[0,1,1, 1,0,1, 1,1,0, 1,1,1, 1,1,1]⟩⟩).indexPlusOne == 4

end ParserProofs.Runtime.JVMClasspathDefault

end

section

/-! ## JVMDataToInverse -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JVMDataObjectSynthesis

open ParserProofs.JVMDataObjectSynthesis
open ParserProofs.Runtime.JVMDataObjectSynthesis (run)

private def shadowed : Array Nominal :=
  #[⟨[], [1]⟩, ⟨[(0, false), (0, true), (1, true)], [2]⟩, ⟨[(0, true)], []⟩]

example : shouldSynthesize 0 shadowed = true := by
  simp [shouldSynthesize, searchGraph, declaration, shadowed,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : shouldSynthesize 1 shadowed = false := by
  simp [shouldSynthesize, searchGraph, declaration, shadowed,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide

private def diamond : Array Nominal :=
  #[⟨[(2, true)], [1, 2]⟩, ⟨[(0, false)], [3]⟩, ⟨[], [3]⟩, ⟨[(0, true)], [0]⟩]

example : shouldSynthesize 0 diamond = false := by
  simp [shouldSynthesize, searchGraph, declaration, diamond,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : shouldSynthesize 1 diamond = true := by
  simp [shouldSynthesize, searchGraph, declaration, diamond,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : shouldSynthesize 2 diamond = false := by
  simp [shouldSynthesize, searchGraph, declaration, diamond,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide

example : (run ⟨#[2, 0, 1, 1, 1, 3, 1, 0]⟩).mask = 5 := by native_decide
example : (run ⟨#[1, 0, 1, 1]⟩).valid = false := by decide +kernel

end ParserProofs.Tests.JVMDataObjectSynthesis
end

section
namespace ParserProofs.Runtime.JVMInverseBranch

theorem accepted_iff (op : UInt8) :
    inverseOpcode op ≠ 0 ↔ 0x99 ≤ op ∧ op ≤ 0xA6 := by
  grind [inverseOpcode]

theorem inverse_pair (op : UInt8) (lo : 0x99 ≤ op) (hi : op ≤ 0xA6) :
    inverseOpcode (inverseOpcode op) = op ∧ inverseOpcode op ≠ op := by
  grind [inverseOpcode]

end ParserProofs.Runtime.JVMInverseBranch
end

end

section

/-! ## JVMRangeToString -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JVMRangeStepPlan

open ParserProofs.JVMRangeStepPlan

example : plan ⟨.intRange, true, true, true, true⟩ .int .int 0 =
    some ⟨.int, .int, .intLiteralAsInt⟩ := by decide

example : plan ⟨.other, true, false, true, false⟩ .int .int 0 =
    some ⟨.char, .int, .intLiteralAsInt⟩ := by decide

example : plan ⟨.other, false, false, true, true⟩ .int .int 0 =
    some ⟨.long, .long, .intLiteralAsLong⟩ := by decide

example : plan ⟨.other, false, true, true, true⟩ .other .other 0 = none := by decide

example : plan ⟨.charProgression, false, false, false, false⟩ .long .other 0 =
    some ⟨.char, .int, .longLiteralRequiresLong⟩ := by decide

example : plan ⟨.intProgression, false, false, false, false⟩ .int .int 0x0000000080000000 =
    some ⟨.int, .int, .intLiteralOutOfRange⟩ := by decide

example : plan ⟨.intProgression, false, false, false, false⟩ .other .long 0 =
    some ⟨.int, .int, .valueRequiresInt⟩ := by decide

example : plan ⟨.longRange, false, false, false, false⟩ .other .int 0 =
    some ⟨.long, .long, .valueRequiresLong⟩ := by decide

example : plan ⟨.longRange, false, false, false, false⟩ .other .long 0 =
    some ⟨.long, .long, .convert⟩ := by decide

end ParserProofs.Tests.JVMRangeStepPlan
end

section
namespace ParserProofs.Tests.JVMSequenceBuilderResolution

open ParserProofs.JVMSequenceBuilderResolution

private def env : Environment :=
  { requiresResolvedLibraryCalls := true
    hasName := true
    localShadowed := false
    kotlin := 1
    sequences := 2
    sequenceName := 3
    iteratorName := 4 }

private def factory (name terminal : Nat) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := true
    isSynthetic := false
    name := name
    fqNameCount := 3
    fqName0 := 1
    fqName1 := 2
    fqName2 := terminal }

private def userFunction (synthetic : Bool) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := false
    isSynthetic := synthetic
    name := 90
    fqNameCount := 3
    fqName0 := 1
    fqName1 := 2
    fqName2 := 3 }

example : scan env [userFunction false, factory 10 3] = (scan env [userFunction false]) := by
  decide

example : resolve env [factory 10 3, factory 10 4] = some 10 := by decide

example : resolve env [factory 10 3, factory 11 3] = none := by decide

example : resolve env [userFunction true, factory 10 3] = some 10 := by decide

example : resolve { env with localShadowed := true } [factory 10 3] = none := by decide

example : resolve { env with requiresResolvedLibraryCalls := false } [factory 10 3] = none := by decide

end ParserProofs.Tests.JVMSequenceBuilderResolution
end

section
namespace ParserProofs.Tests.JVMStringFormat

open ParserProofs.JVMStringFormat

private def exactShape (argumentCount : Nat) : CallShape := {
  symbolName := 40, formatName := 40,
  parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
  kotlinName := 1, stringName := 2, companionName := 3,
  argumentCount := argumentCount
}

example : applies (exactShape 1) = true := by decide
example : applies (exactShape 0) = false := by decide
example : applies { exactShape 2 with parentFirst := 99 } = false := by decide
example : applies { exactShape 2 with parentSegmentCount := 4 } = false := by decide
example : applies { exactShape 2 with symbolName := 41 } = false := by decide

example : evaluationSteps true [true, false, true] =
    [.receiver, .format, .spread 0, .snapshot 0, .value 1,
     .spread 2, .snapshot 2, .pack, .call] := by decide

example : evaluationSteps false [false, false] =
    [.format, .value 0, .value 1, .pack, .call] := by decide

example : ParserProofs.JVMStringFormat.encodeDecision true (evaluationSteps false [true]) =
    [1, 5, 2, 0, 4, 0, 5, 0, 6, 0, 7, 0] := by decide

example : ParserProofs.JVMStringFormat.encodeDecision false [] = [0] := by decide

end ParserProofs.Tests.JVMStringFormat
end

end
