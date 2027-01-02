import ParserProofs.KIRCore
import ParserProofs.VirtualCallPlanning
import Std.Data.HashSet.Lemmas
import ParserProofs.Runtime.KIRCoreRuntime
import ParserProofs.Runtime.InterpreterDispatchRuntime

section

/-! ## InterpreterGraph -/

namespace ParserProofs.Tests.InterpreterGraph

open ParserProofs.InterpreterGraph

example : analyze [⟨false, [⟨0,0,0⟩]⟩, ⟨false, [⟨5,0,0⟩]⟩] 0 = success := by decide
example : analyze [⟨false, [⟨7,2,0⟩]⟩, ⟨false, [⟨7,1,0⟩]⟩] 0 = success :=
  mutual_recursion_terminates_instance
example : analyze [⟨false, [⟨7,2,0⟩, ⟨7,3,0⟩]⟩, ⟨false, [⟨5,0,0⟩]⟩,
    ⟨false, [⟨4,0,77⟩]⟩] 0 = failure 2 0 4 77 :=
  depth_first_failure_order_instance
example : analyze [⟨true, []⟩] 0 = failure 0 65535 6 0 := by decide

end ParserProofs.Tests.InterpreterGraph

end

section

/-! ## KIRLabelRelocation -/

namespace ParserProofs.Tests.KIRLabelRelocation

open ParserProofs.KIRLabelRelocation

-- Label sharing: one definition referenced by a jump and a conditional jump
-- moves all three occurrences to the same fresh id, keeping the sparse
-- source ids densely packed above the existing maximum.
def sparseShared : List Row := [
  ⟨.labelDef, 10000⟩, ⟨.jump, 10000⟩, ⟨.plainTarget, 10007⟩, ⟨.labelDef, 10007⟩, ⟨.jump, 20000⟩
]

example : relocate sparseShared (some 10007) = [
  ⟨.labelDef, 10008⟩, ⟨.jump, 10008⟩, ⟨.plainTarget, 10009⟩, ⟨.labelDef, 10009⟩, ⟨.jump, 10010⟩
] := by native_decide

-- Boundary: the trigger is inclusive, so a lowest id equal to the existing
-- maximum still relocates.
example : (relocate sparseShared (some 10000)).head? = some ⟨.labelDef, 10001⟩ := by native_decide

-- One past the boundary the stream already clears the existing maximum and
-- passes through unchanged.
example : relocate sparseShared (some 9999) = sparseShared := by native_decide

-- Without an existing maximum there is nothing to collide with.
example : relocate sparseShared none = sparseShared := by decide

-- External/internal targets: a marker whose decoded target is defined in the
-- same stream relocates with it and stays a marker; a marker to a target the
-- stream does not define belongs to an enclosing scope and passes through.
def mixedMarkers : List Row := [
  ⟨.jump, -5⟩, ⟨.labelDef, 5⟩, ⟨.jump, -7⟩
]

example : relocate mixedMarkers (some 5) = [
  ⟨.jump, -6⟩, ⟨.labelDef, 6⟩, ⟨.jump, -7⟩
] := by native_decide

-- The marker round-trip holds for the positive labels the lowering pipeline
-- hands out, which is what keeps an enclosing-loop jump decodable after any
-- number of relocations.
example : labelFor (markerFor 10000) = some 10000 := by decide

-- Rows without any label-carrying instruction have an empty id set, so they
-- never relocate even when the existing stream is saturated.
example : relocate ([] : List Row) (some 3) = [] := by decide +kernel

-- A stream of only externally-scoped jumps has no local ids either; nothing
-- is remapped even though the operands are negative markers.
example : relocate [⟨.jump, -5⟩] (some 10000) = [⟨.jump, -5⟩] := by decide +kernel

private def relocated (rows : Array UInt64) :=
  ParserProofs.Runtime.KIRLabelRelocationScan.run ⟨rows, true, 7⟩

#guard (relocated #[]).valid
#guard (relocated #[0, 7, 1, 7, 0, 20]).targets == #[8, 8, 9]
#guard !(relocated #[0, 7, 3, 7, 1, 7]).valid
#guard
  let result := relocated #[0, 7, 1, 0x100000000]
  !result.valid && result.targets.isEmpty

end ParserProofs.Tests.KIRLabelRelocation

namespace ParserProofs.Tests.KIRLabelVerification

private def verified (words : Array UInt64) :=
  ParserProofs.Runtime.KIRLabelVerification.run ⟨words⟩

#guard (verified #[0, 4]).valid == 1
#guard (verified #[0, 2, 9, 1, 4, 7, 2, 5, 8, 1, 6]).failures == #[9, 7]
#guard (verified #[0, 1, 9, 1, 4, 7, 3, 5]).valid == 0
#guard
  let result := verified #[0, 1, 9, 1, 4, 7, 2, 0x100000000]
  result.valid == 0 && result.failures.isEmpty

end ParserProofs.Tests.KIRLabelVerification

end

section

/-! ## NormalCompletion -/

namespace ParserProofs.Tests.NormalCompletion

open ParserProofs.NormalCompletion

private abbrev Probe := Query × Nat

private def trace (shape : Shape) (inlined : Bool) (count : Nat) (yes : List Probe) :
    Bool × List Probe :=
  (ParserProofs.NormalCompletion.decide shape inlined count fun query index =>
    (modifyGet fun visited => (yes.contains (query, index), visited ++ [(query, index)])) :
      StateM (List Probe) Bool).run []

example : trace .ifExpr false 0 [] = (false, [(.isNothing, 0), (.primary, 0)]) := by decide

example : trace .ifExpr false 0 [(.primary, 0), (.secondary, 0)] =
    (true, [(.isNothing, 0), (.primary, 0), (.secondary, 0)]) := by decide

example : trace .whenExpr false 2 [(.primary, 0)] =
    (true, [(.isNothing, 0), (.primary, 0), (.isExhaustive, 0)]) := by decide

example : trace .whenExpr false 3 [(.primary, 0), (.isExhaustive, 0), (.alternative, 1)] =
    (true, [(.isNothing, 0), (.primary, 0), (.isExhaustive, 0), (.alternative, 0),
      (.alternative, 1)]) := by decide +kernel

example : trace .tryExpr false 2 [(.primary, 0), (.alternative, 0)] =
    (false, [(.isNothing, 0), (.finallyBody, 0)]) := by decide

example : trace .tryExpr false 2 [(.finallyBody, 0), (.primary, 0)] =
    (true, [(.isNothing, 0), (.finallyBody, 0), (.primary, 0)]) := by decide

example : trace .tryExpr true 2 [(.finallyBody, 0), (.alternative, 0), (.isNothing, 0)] =
    (true, [(.finallyBody, 0), (.primary, 0), (.alternative, 0)]) := by decide +kernel

example : trace .block true 2 [(.containsBlockReturn, 1), (.alternative, 0)] =
    (true, [(.directBlockReturn, 0), (.containsBlockReturn, 0), (.alternative, 0),
      (.directBlockReturn, 1), (.containsBlockReturn, 1)]) := by decide +kernel

example : trace .block true 2 [(.containsBlockReturn, 1)] =
    (false, [(.directBlockReturn, 0), (.containsBlockReturn, 0), (.alternative, 0)]) := by decide +kernel

example : trace .returnExpr true 0 [(.returnsThroughLambda, 0), (.hasLambdaReturnTarget, 0)] =
    (false, [(.returnsThroughLambda, 0)]) := by decide

example : trace .returnExpr true 0 [(.hasLambdaReturnTarget, 0), (.isNothing, 0)] =
    (true, [(.returnsThroughLambda, 0), (.hasLambdaReturnTarget, 0)]) := by decide

example : trace .indexed false 2 [(.guardedReceiver, 0), (.primary, 0)] =
    (true, [(.isNothing, 0), (.guardedReceiver, 0), (.primary, 0)]) := by decide

example : trace .call false 2 [(.primary, 0), (.alternative, 0)] =
    (false, [(.isNothing, 0), (.primary, 0), (.alternative, 0), (.alternative, 1)]) := by decide +kernel

example : trace .call false 2 [(.primary, 0), (.alternative, 0), (.alternative, 1),
      (.hasInlineSignature, 0)] =
    (false, [(.isNothing, 0), (.primary, 0), (.alternative, 0), (.alternative, 1),
      (.hasInlineSignature, 0), (.inlineBodyCompletes, 0)]) := by decide +kernel

end ParserProofs.Tests.NormalCompletion

end

section

/-! ## TailrecPlan -/


namespace ParserProofs.Tests.TailrecPlan

open ParserProofs.TailrecPlan

private def site : CallSite :=
  ⟨0, some 12, 3, some 1, some 4, false, []⟩

private def body : Array Instruction :=
  #[.other, .checkThrown 4 5, .copy 1 2, .jump 6, .other, .rethrow 4, .returnValue 2 false]

-- Simplify hash-set membership through its public lemmas rather than
-- asking decidable equality to reduce the hash table implementation.
example : planCall body 12 13 3 site = some ⟨[0, 1, 2], [0, 1, 2]⟩ := by
  simp (config := { autoUnfold := true }) [planCall, canReenter, isTailContinuation,
    planArguments, body, site, Std.HashSet.contains_insert]
  decide

example : planCall body 12 13 3 { site with callee := some 99 } = none := by decide

example : planCall (body.set! 5 (.rethrow 9)) 12 13 3 site = none := by decide

example : planCall (body.set! 3 (.jump 3)) 12 13 3 site = none := by
  simp (config := { autoUnfold := true }) [planCall, canReenter, isTailContinuation,
    body, site, Std.HashSet.contains_insert]

example : planCall (body.set! 2 .other) 12 13 3 site = none := by decide

example : planCall body 12 13 3 { site with callee := some 13 } = none := by decide

example :
    planCall body 12 13 3 { site with callee := some 13, defaultMasks := [0, 4294967296] } =
      none := by decide

example :
    planCall body 12 13 3
        { site with callee := some 13, argumentCount := 5, defaultMasks := [0, 0] } =
      some ⟨[0, 1, 2], [0, 1, 2]⟩ := by
  simp (config := { autoUnfold := true }) [planCall, canReenter, isTailContinuation,
    planArguments, body, site, Std.HashSet.contains_insert]
  decide

end ParserProofs.Tests.TailrecPlan

end

section

/- Original module: TailResultConversion. -/

namespace ParserProofs.Tests.TailResultConversion

open ParserProofs.TailResultConversion

private def nameBytes (name : String) : List UInt8 := name.toUTF8.toList

example : isTailResultConversionCallee (nameBytes "kk_op_cast_static") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "__kk_unbox_int_static") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "__kk_box_long_nonnull_static") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "__kk_box_unknown_static") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_box_long_nonnull") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_int_narrow_tagged") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_long_narrow_tagged") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_boxer") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_op_cas") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_unbo") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_bo") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_int_narro") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_long_narro") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "ukk_box_int") = false := by
  decide +kernel

end ParserProofs.Tests.TailResultConversion

end

section

/- Original module: InterpreterEquality. -/

-- KIRCore also exposes an interpreter run; retain the original test binding.
local notation "run" => ParserProofs.Runtime.InterpreterEquality.run

namespace ParserProofs.Tests.InterpreterEquality

open ParserProofs.Runtime.InterpreterEquality

example : run ⟨0, 1, 1, 0x80000000, 0, 0⟩ = ⟨0⟩ := by native_decide
example : run ⟨1, 1, 1, 0x7ff0000000000001, 0xfff8000000000002, 0⟩ = ⟨1⟩ := by native_decide
example : run ⟨4, 1, 1, 0x8000000000000000, 0, 2⟩ = ⟨1⟩ := by native_decide
example : run ⟨5, 1, 1, 0x7fc00000, 0x7fc00000, 5⟩ = ⟨1⟩ := by native_decide

example (lhs rhs : UInt64) : run ⟨4, 0, 0, lhs, rhs, 4⟩ = ⟨1⟩ := by rfl
example (lhs rhs : UInt64) : run ⟨5, 0, 0, lhs, rhs, 0⟩ = ⟨1⟩ := by rfl
example (lhs rhs : UInt64) : run ⟨4, 1, 0, lhs, rhs, 2⟩ = ⟨2⟩ := by rfl
example (lhs rhs : UInt64) : run ⟨5, 2, 2, lhs, rhs, 1⟩ = ⟨4⟩ := by rfl

end ParserProofs.Tests.InterpreterEquality

end

section

/- Original module: ErasedVirtualReceiver. -/


namespace ParserProofs.Tests.ErasedVirtualReceiver

open ParserProofs.ErasedVirtualReceiver

private def bounds : Nat → Option Node
  | 1 => some (.parameter 11 false false 2 0)
  | 2 => some (.parameter 12 true true 3 4)
  | 3 => some .other
  | 4 => some .other
  | 5 => some .nonNullAny
  | 6 => some (.parameter 13 false false 7 0)
  | 7 => some (.parameter 13 false true 3 4)
  | 8 => some (.parameter 14 false false 0 0)
  | _ => none

example : erasure bounds 8 (.single 1) = some 4 := by native_decide
example : erasure bounds 8 (.intersection [1, 5]) = some 4 := by native_decide
example : erasure bounds 8 (.intersection [5, 1]) = some 4 := by native_decide
example : erasure bounds 8 (.intersection [5, 2]) = none := by native_decide
example : erasure bounds 8 (.intersection [5, 1, 3]) = none := by native_decide
example : erasure bounds 8 (.intersection [1, 3]) = none := by native_decide
example : erasure bounds 8 (.single 2) = none := by native_decide
example : erasure bounds 8 (.single 6) = none := by native_decide
example : erasure bounds 8 (.single 8) = none := by native_decide

example : needsCheckcast true false false false false = true := by decide
example : needsCheckcast true false true false false = true := by decide
example : needsCheckcast true false true true false = false := by decide
example : needsCheckcast true true false false false = false := by decide
example : needsCheckcast false false false false false = false := by decide

end ParserProofs.Tests.ErasedVirtualReceiver

end

section
namespace ParserProofs.Tests.KIRReadInputWire

private def missing : UInt64 := 0xffffffffffffffff
private def emptyFrame : Array UInt64 := #[1, 0, 1, 2, 3, 0, missing, 0, 0, 0]
private def frame : Array UInt64 :=
  #[1, 0, 1, 2, 3, 15, 4, 10, 4, 20, 1, 5, 6, 1, 0, missing, 0, missing, 1, 19, missing, 1, 0, 0, missing]

#guard (ParserProofs.Runtime.KIRReadInput.decode emptyFrame).map ParserProofs.Runtime.KIRReadInput.encodeInput == some emptyFrame
#guard (ParserProofs.Runtime.KIRReadInput.decode frame).map ParserProofs.Runtime.KIRReadInput.encodeInput == some frame
#guard
  let crossFile := (frame.setIfInBounds 8 5).setIfInBounds 9 1
  (ParserProofs.Runtime.KIRReadInput.decode crossFile).map ParserProofs.Runtime.KIRReadInput.encodeInput == some crossFile
#guard (ParserProofs.Runtime.KIRReadInput.run ⟨emptyFrame⟩).valid == 1 && (ParserProofs.Runtime.KIRReadInput.run ⟨emptyFrame⟩).output == emptyFrame.push 0
#guard
  let result := ParserProofs.Runtime.KIRReadInput.run ⟨frame⟩
  result.valid == 1 && result.output == frame ++ #[1, missing, missing, 0]
#guard (List.range frame.size).all fun n => (ParserProofs.Runtime.KIRReadInput.decode (frame.extract 0 n)).isNone
#guard
  ([#[], frame.push 0, frame.setIfInBounds 0 2, frame.setIfInBounds 1 0x80000000,
    frame.setIfInBounds 2 0x100000000, frame.setIfInBounds 5 16, frame.setIfInBounds 7 0x8000000000000000,
    frame.setIfInBounds 9 9, frame.setIfInBounds 10 missing, frame.setIfInBounds 11 0x100000000,
    frame.setIfInBounds 13 missing, frame.setIfInBounds 14 0x80000000,
    frame.setIfInBounds 15 0xfffffffffffffffe, frame.setIfInBounds 16 14, frame.setIfInBounds 18 missing,
    frame.setIfInBounds 19 20, frame.setIfInBounds 20 0, frame.setIfInBounds 21 missing,
    frame.setIfInBounds 22 missing, frame.setIfInBounds 23 1] : List (Array UInt64)).all
    fun words => (ParserProofs.Runtime.KIRReadInput.decode words).isNone && (ParserProofs.Runtime.KIRReadInput.run ⟨words⟩).valid == 0

end ParserProofs.Tests.KIRReadInputWire
end
