namespace ParserProofs.KlibStoredBlock

structure Input where
  bitCount : Nat
  index : Nat
  inputCount : Nat
  outputRemaining : Nat
  lenLo : Nat
  lenHi : Nat
  nlenLo : Nat
  nlenHi : Nat
deriving DecidableEq

inductive PlanError where
  | truncatedInput
  | lenMismatch
  | outputLimit
deriving DecidableEq

structure Plan where
  alignedPosition : Nat
  length : Nat
  copyStart : Nat
  copyEnd : Nat
  nextPosition : Nat
deriving DecidableEq

def lengthOf (lo hi : Nat) : Nat := lo + hi * 256

def plan (input : Input) : Except PlanError Plan :=
  let bufferedBytes := input.bitCount / 8
  if bufferedBytes > input.index then
    .error .truncatedInput
  else
    let aligned := input.index - bufferedBytes
    if aligned + 4 > input.inputCount then
      .error .truncatedInput
    else
      let len := lengthOf input.lenLo input.lenHi
      let nlen := lengthOf input.nlenLo input.nlenHi
      if len + nlen = 65535 then
        if len > input.outputRemaining then
          .error .outputLimit
        else if aligned + 4 + len > input.inputCount then
          .error .truncatedInput
        else
          let start := aligned + 4
          let finish := start + len
          .ok {
          alignedPosition := aligned
          length := len
          copyStart := start
          copyEnd := finish
          nextPosition := finish
          }
      else
        .error .lenMismatch

theorem plan_success_properties {input : Input} {result : Plan}
    (success : plan input = .ok result) :
    result.alignedPosition = input.index - input.bitCount / 8 ∧
      result.length + lengthOf input.nlenLo input.nlenHi = 65535 ∧
      result.copyStart = result.alignedPosition + 4 ∧
      result.copyEnd = result.copyStart + result.length ∧
      result.copyEnd ≤ input.inputCount ∧
      result.length ≤ input.outputRemaining ∧
      result.nextPosition = result.copyEnd := by
  simp only [plan] at success
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  simp only [Except.ok.injEq] at success
  subst result
  rename_i hbuf hhead hmismatch hlimit hpayload
  exact ⟨rfl, hmismatch, rfl, rfl, Nat.le_of_not_gt hpayload, Nat.le_of_not_gt hlimit, rfl⟩

example : plan {
  bitCount := 5, index := 1, inputCount := 7, outputRemaining := 2,
  lenLo := 2, lenHi := 0, nlenLo := 253, nlenHi := 255
} = .ok { alignedPosition := 1, length := 2, copyStart := 5, copyEnd := 7, nextPosition := 7 } := rfl

example : plan {
  bitCount := 5, index := 1, inputCount := 6, outputRemaining := 2,
  lenLo := 2, lenHi := 0, nlenLo := 253, nlenHi := 255
} = .error .truncatedInput := rfl

end ParserProofs.KlibStoredBlock
