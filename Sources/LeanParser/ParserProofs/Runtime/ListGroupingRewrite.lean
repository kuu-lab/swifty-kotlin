set_option warningAsError true

namespace ParserProofs.Runtime.ListGroupingRewrite

structure Input where
  callee : UInt8
  argumentCount : UInt8
  receiverIsList : UInt8
  hasDestination : UInt8

structure Result where
  plan : UInt32

private def pack
    (target argumentCount argument0 argument1 argument2 argument3 argument4 resultKind stepCount step0 step1 step2 : UInt8) : UInt32 :=
  UInt32.ofNat target.toNat |||
    (UInt32.ofNat argumentCount.toNat <<< 3) |||
    (UInt32.ofNat argument0.toNat <<< 6) |||
    (UInt32.ofNat argument1.toNat <<< 9) |||
    (UInt32.ofNat argument2.toNat <<< 12) |||
    (UInt32.ofNat argument3.toNat <<< 15) |||
    (UInt32.ofNat argument4.toNat <<< 18) |||
    (UInt32.ofNat resultKind.toNat <<< 21) |||
    (UInt32.ofNat stepCount.toNat <<< 23) |||
    (UInt32.ofNat step0.toNat <<< 26) |||
    (UInt32.ofNat step1.toNat <<< 28) |||
    (UInt32.ofNat step2.toNat <<< 30)

private def noPlan : Result := ⟨0⟩

private def accepted (target argumentCount argument0 argument1 argument2 argument3 argument4 hasDestination : UInt8) : Result :=
  ⟨pack target argumentCount argument0 argument1 argument2 argument3 argument4 1
    (if hasDestination == 0 then 0 else 3)
    (if hasDestination == 0 then 0 else 1)
    (if hasDestination == 0 then 0 else 2)
    (if hasDestination == 0 then 0 else 3)⟩

-- @describe scalar
def run (input : Input) : Result :=
  if input.receiverIsList == 0 then noPlan
  else if input.callee == 1 && input.argumentCount == 2 then
    accepted 1 3 0 1 7 7 7 input.hasDestination
  else if input.callee == 1 && input.argumentCount == 3 then
    accepted 1 3 0 1 2 7 7 input.hasDestination
  else if input.callee == 1 && input.argumentCount == 4 then
    accepted 2 5 0 1 2 3 7 input.hasDestination
  else if input.callee == 1 && input.argumentCount == 5 then
    accepted 2 5 0 1 2 3 4 input.hasDestination
  else if input.callee == 2 && input.argumentCount == 2 then
    accepted 3 3 0 1 7 7 7 input.hasDestination
  else if input.callee == 2 && input.argumentCount == 3 then
    accepted 3 3 0 1 2 7 7 input.hasDestination
  else if input.callee == 2 && input.argumentCount == 4 then
    accepted 4 5 0 1 2 3 7 input.hasDestination
  else if input.callee == 2 && input.argumentCount == 5 then
    accepted 4 5 0 1 2 3 4 input.hasDestination
  else noPlan

private def threeBits (value : UInt32) (shift : Nat) : Nat :=
  value.toNat / 2 ^ shift % 8

private def twoBits (value : UInt32) (shift : Nat) : Nat :=
  value.toNat / 2 ^ shift % 4

theorem groupBySingleSelectorPlan :
    let plan := (run ⟨1, 2, 1, 1⟩).plan
    threeBits plan 0 = 1 ∧ threeBits plan 3 = 3 ∧ threeBits plan 6 = 0 ∧
      threeBits plan 9 = 1 ∧ threeBits plan 12 = 7 ∧ twoBits plan 21 = 1 ∧
      threeBits plan 23 = 3 ∧ twoBits plan 26 = 1 ∧ twoBits plan 28 = 2 ∧
      twoBits plan 30 = 3 := by
  decide

theorem associateBySingleSelectorPlan :
    let plan := (run ⟨2, 3, 1, 1⟩).plan
    threeBits plan 0 = 3 ∧ threeBits plan 3 = 3 ∧ threeBits plan 6 = 0 ∧
      threeBits plan 9 = 1 ∧ threeBits plan 12 = 2 ∧ twoBits plan 21 = 1 ∧
      threeBits plan 23 = 3 := by
  decide

theorem groupByDualSelectorPlan :
    let plan := (run ⟨1, 4, 1, 1⟩).plan
    threeBits plan 0 = 2 ∧ threeBits plan 3 = 5 ∧ threeBits plan 6 = 0 ∧
      threeBits plan 9 = 1 ∧ threeBits plan 12 = 2 ∧ threeBits plan 15 = 3 ∧
      threeBits plan 18 = 7 ∧ twoBits plan 21 = 1 ∧ threeBits plan 23 = 3 := by
  decide

theorem associateByDualSelectorWithoutDestination :
    let plan := (run ⟨2, 5, 1, 0⟩).plan
    threeBits plan 0 = 4 ∧ threeBits plan 3 = 5 ∧ threeBits plan 6 = 0 ∧
      threeBits plan 9 = 1 ∧ threeBits plan 12 = 2 ∧ threeBits plan 15 = 3 ∧
      threeBits plan 18 = 4 ∧ twoBits plan 21 = 1 ∧ threeBits plan 23 = 0 := by
  decide

theorem unsupportedReceiverDoesNotRewrite : (run ⟨1, 3, 0, 1⟩).plan = 0 := by
  decide

end ParserProofs.Runtime.ListGroupingRewrite
