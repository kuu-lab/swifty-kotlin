namespace ParserProofs.Runtime.JVMInlineBodyDeferral

structure Input where
  tokenKinds : ByteArray
  statementGroupCount : Nat

structure Result where
  eligible : Bool

-- Raw statement token tags: class, interface, object, typealias, super, and contract identifier.
def excludesDeferral : UInt8 → Bool
  | 1 | 2 | 3 | 4 | 5 | 6 => true
  | _ => false

-- @describe word
def run (input : Input) : Result :=
  ⟨decide (1 < input.statementGroupCount) && !input.tokenKinds.data.any excludesDeferral⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = true ↔
      1 < input.statementGroupCount ∧ input.tokenKinds.data.any excludesDeferral = false := by
  simp [run]

end ParserProofs.Runtime.JVMInlineBodyDeferral
