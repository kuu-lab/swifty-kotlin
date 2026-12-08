set_option warningAsError true

namespace ParserProofs.Runtime.EnumEntriesRewrite

structure Input where
  isProperty : UInt8
  hasEntriesName : UInt8
  isSynthetic : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if input.isProperty != 0 && input.hasEntriesName != 0 && input.isSynthetic != 0
    then 1 else 0⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = 1 ↔
      input.isProperty ≠ 0 ∧ input.hasEntriesName ≠ 0 ∧ input.isSynthetic ≠ 0 := by
  simp [run, Bool.and_eq_true, and_assoc]

theorem user_declared_is_preserved (input : Input) (userDeclared : input.isSynthetic = 0) :
    (run input).eligible = 0 := by
  simp [run, userDeclared]

end ParserProofs.Runtime.EnumEntriesRewrite
