namespace ParserProofs.Runtime.KlibIdSignatureScalars

structure Input where
  hasFixedMemberId : Bool
  fixedMemberId : UInt64
  hasVarintMemberId : Bool
  varintMemberId : UInt64
  hasFlags : Bool
  flags : UInt64

structure Result where
  hasMemberId : Bool
  memberId : UInt64
  flags : UInt64

-- @describe word
def run (input : Input) : Result :=
  let (present, memberId) :=
    if input.hasFixedMemberId then (true, input.fixedMemberId)
    else if input.hasVarintMemberId then (true, input.varintMemberId)
    else (false, 0)
  ⟨present, memberId, if input.hasFlags then input.flags else 0⟩

theorem fixed_member_id_takes_precedence (input : Input) (present : input.hasFixedMemberId = true) :
    (run input).hasMemberId = true ∧ (run input).memberId = input.fixedMemberId := by
  simp [run, present]

theorem missing_fields_use_defaults (input : Input) (fixed : input.hasFixedMemberId = false)
    (varint : input.hasVarintMemberId = false) (flags : input.hasFlags = false) :
    (run input).hasMemberId = false ∧ (run input).flags = 0 := by
  simp [run, fixed, varint, flags]

end ParserProofs.Runtime.KlibIdSignatureScalars
