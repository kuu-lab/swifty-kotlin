namespace ParserProofs.Runtime.ConsolePrintRewrite

structure Input where
  argumentCount : UInt64
  hasResolvedSymbol : Bool
  qualifiedNameCount : UInt64
  hasKotlinPrefix : Bool
  hasIoPrefix : Bool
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
  else if input.hasResolvedSymbol &&
      !(input.qualifiedNameCount == 3 && input.hasKotlinPrefix && input.hasIoPrefix) then .keep
  else
    let name := if !input.hasResolvedSymbol then input.callee else input.resolvedName
    if name == input.printlnName then
      if input.argumentCount == 0 then .printlnEmpty else .printlnValue
    else if name == input.printName then
      if input.argumentCount == 0 then .printEmpty else .printValue
    else .keep

theorem excessArgumentsKeep (input : Input) (arity : input.argumentCount > 1) :
    select input = .keep := by
  simp [select, arity]

theorem resolvedOutsideConsoleKeeps (input : Input) (resolved : input.hasResolvedSymbol = true)
    (qualified : (input.qualifiedNameCount == 3 && input.hasKotlinPrefix && input.hasIoPrefix) = false) :
    select input = .keep := by
  simp [select, resolved, qualified]

theorem resolvedUsesSymbolName (input : Input) (resolved : input.hasResolvedSymbol = true)
    (callee : UInt32) : select { input with callee } = select input := by
  simp [select, resolved]

theorem unresolvedEmptyPrintln (input : Input) (unresolved : input.hasResolvedSymbol = false)
    (arity : input.argumentCount = 0) (name : input.callee = input.printlnName) :
    select input = .printlnEmpty := by
  simp [select, unresolved, arity, name]

structure Result where
  action : Rewrite

-- @describe scalar
def run (input : Input) : Result :=
  ⟨select input⟩

end ParserProofs.Runtime.ConsolePrintRewrite
