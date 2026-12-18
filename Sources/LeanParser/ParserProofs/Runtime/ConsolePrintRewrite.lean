namespace ParserProofs.Runtime.ConsolePrintRewrite

structure Input where
  argumentCount : UInt64
  hasResolvedSymbol : UInt8
  qualifiedNameCount : UInt64
  hasKotlinPrefix : UInt8
  hasIoPrefix : UInt8
  resolvedName : UInt32
  callee : UInt32
  printName : UInt32
  printlnName : UInt32

inductive Rewrite where
  | keep
  | printEmpty
  | printlnEmpty
  | printValue
  | printlnValue

def select (input : Input) : Rewrite :=
  if input.argumentCount > 1 then .keep
  else if input.hasResolvedSymbol != 0 &&
      !(input.qualifiedNameCount == 3 && input.hasKotlinPrefix != 0 && input.hasIoPrefix != 0) then .keep
  else
    let name := if input.hasResolvedSymbol == 0 then input.callee else input.resolvedName
    if name == input.printlnName then
      if input.argumentCount == 0 then .printlnEmpty else .printlnValue
    else if name == input.printName then
      if input.argumentCount == 0 then .printEmpty else .printValue
    else .keep

theorem excessArgumentsKeep (input : Input) (arity : input.argumentCount > 1) :
    select input = .keep := by
  simp [select, arity]

theorem resolvedOutsideConsoleKeeps (input : Input) (resolved : input.hasResolvedSymbol ≠ 0)
    (qualified : (input.qualifiedNameCount == 3 && input.hasKotlinPrefix != 0 && input.hasIoPrefix != 0) = false) :
    select input = .keep := by
  simp [select, resolved, qualified]

theorem resolvedUsesSymbolName (input : Input) (resolved : input.hasResolvedSymbol ≠ 0)
    (callee : UInt32) : select { input with callee } = select input := by
  simp [select, resolved]

theorem unresolvedEmptyPrintln (input : Input) (unresolved : input.hasResolvedSymbol = 0)
    (arity : input.argumentCount = 0) (name : input.callee = input.printlnName) :
    select input = .printlnEmpty := by
  simp [select, unresolved, arity, name]

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match select input with
  | .keep => ⟨0⟩
  | .printEmpty => ⟨1⟩
  | .printlnEmpty => ⟨2⟩
  | .printValue => ⟨3⟩
  | .printlnValue => ⟨4⟩

end ParserProofs.Runtime.ConsolePrintRewrite
