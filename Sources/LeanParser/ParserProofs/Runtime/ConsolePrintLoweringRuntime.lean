import KIRProofs.InlineAndAliasLoweringPlans

namespace ParserProofs.Runtime.ConsolePrintPrimitive

open ParserProofs.ConsolePrintPrimitive

structure Input where
  words : Array UInt64
  nodeCount : Nat

structure Result where
  primitive : Option Primitive

private def decode (words : Array UInt64) (nodeCount : Nat) :
    Option (Array (Nat × Producer)) := do
  let mut producers := #[]
  let mut cursor := 0
  for _ in [0:words.size / 3] do
    if cursor == words.size then break
    let result := (← words[cursor]?).toNat
    let tag ← words[cursor + 1]?
    let payload := (← words[cursor + 2]?).toNat
    guard (result < nodeCount)
    cursor := cursor + 3
    match tag with
    | 0 =>
      guard (payload < nodeCount)
      producers := producers.push (result, .copy payload)
    | 1 =>
      guard (cursor + payload ≤ words.size)
      let bytes := (words.extract cursor (cursor + payload)).map UInt64.toUInt8
      let callee ← String.fromUTF8? ⟨bytes⟩
      producers := producers.push (result, .call callee)
      cursor := cursor + payload
    | _ => none
  guard (cursor == words.size)
  return producers

-- @describe word ParserProofs.Runtime.ConsolePrintPrimitive.run
def run (input : Input) : Result :=
  ⟨(decode input.words input.nodeCount).bind (infer input.nodeCount 0)⟩

end ParserProofs.Runtime.ConsolePrintPrimitive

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

-- @describe scalar ParserProofs.Runtime.ConsolePrintRewrite.run
def run (input : Input) : Result :=
  ⟨select input⟩

end ParserProofs.Runtime.ConsolePrintRewrite
