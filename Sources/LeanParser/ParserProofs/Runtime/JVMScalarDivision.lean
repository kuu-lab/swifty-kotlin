namespace ParserProofs.Runtime.JVMScalarDivision

structure Input where
  operation : UInt8
  receiver : UInt8
  argument : UInt8
  argumentCount : UInt64
  isSpread : UInt8
  label : UInt8
  declaration : UInt8
  nameCount : UInt64
  isKotlinPackage : UInt8
  member : UInt8
  owner : UInt8

structure Result where
  plan : UInt8

private def isSigned (carrier : UInt8) : Bool :=
  carrier == 1 || carrier == 2 || carrier == 3 || carrier == 4

private def isFloating (carrier : UInt8) : Bool :=
  carrier == 5 || carrier == 6

private def acceptsArguments (input : Input) : Bool :=
  input.argumentCount == 1 && input.isSpread == 0 &&
    (input.label == 0 || (input.operation == 1 && input.label == 1))

private def acceptsSymbol (input : Input) : Bool :=
  input.declaration == 0 ||
    (input.declaration == 1 && input.isKotlinPackage == 1 && input.member == input.operation &&
      (input.nameCount == 2 || (input.nameCount == 3 && input.owner == input.receiver)))

-- @describe scalar
def run (input : Input) : Result :=
  if !acceptsArguments input || !acceptsSymbol input then ⟨0⟩
  else if (input.operation == 1 || input.operation == 2) &&
      isSigned input.receiver && isSigned input.argument then ⟨1⟩
  else if input.operation == 2 && isFloating input.receiver && isFloating input.argument then ⟨2⟩
  else ⟨0⟩

theorem user_declaration_rejected (input : Input) (h : input.declaration = 2) :
    (run input).plan = 0 := by
  simp [run, acceptsSymbol, h]

theorem missing_symbol_rejected (input : Input) (h : input.declaration = 3) :
    (run input).plan = 0 := by
  simp [run, acceptsSymbol, h]

theorem different_primitive_owner_rejected (input : Input)
    (hDeclaration : input.declaration = 1) (hCount : input.nameCount = 3)
    (hOwner : input.owner ≠ input.receiver) : (run input).plan = 0 := by
  simp [run, acceptsSymbol, hDeclaration, hCount, hOwner]

theorem floor_div_accepts_named_other (input : Input)
    (hOperation : input.operation = 1) (hCount : input.argumentCount = 1)
    (hSpread : input.isSpread = 0) (hLabel : input.label = 1)
    (hSymbol : acceptsSymbol input = true)
    (hReceiver : isSigned input.receiver = true) (hArgument : isSigned input.argument = true) :
    (run input).plan = 1 := by
  simp [run, acceptsArguments, hOperation, hCount, hSpread, hLabel, hSymbol, hReceiver, hArgument]

theorem mod_rejects_named_arguments (input : Input)
    (hOperation : input.operation = 2) (hLabel : input.label ≠ 0) : (run input).plan = 0 := by
  simp [run, acceptsArguments, hOperation, hLabel]

theorem floor_div_has_no_floating_plan (input : Input) (h : input.operation = 1) :
    (run input).plan ≠ 2 := by
  simp only [run, h]
  split
  · decide
  · split
    · decide
    · simp

theorem floating_mod_ready (input : Input)
    (hOperation : input.operation = 2)
    (hArgs : acceptsArguments input = true) (hSymbol : acceptsSymbol input = true)
    (hReceiver : isFloating input.receiver = true) (hArgument : isFloating input.argument = true) :
    (run input).plan = 2 := by
  have notSigned (carrier : UInt8) (hf : isFloating carrier = true) : isSigned carrier = false := by
    simp only [isFloating, Bool.or_eq_true, beq_iff_eq] at hf
    rcases hf with h | h <;> simp [isSigned, h]
  simp [run, hOperation, hArgs, hSymbol, notSigned _ hReceiver, hReceiver, hArgument]

end ParserProofs.Runtime.JVMScalarDivision
