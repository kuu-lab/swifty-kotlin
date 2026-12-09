import ParserProofs.PrimaryConstructorHeader

namespace ParserProofs.LocalNominalHeader

open TypeArguments.FFI

structure Token where
  lex : LexToken := {}
  labelName : Bool := false
  declarationName : Bool := false

structure Head where
  index : Nat
  hasName : Bool
  deriving DecidableEq, Repr

def findHead (input : Input) (isLabelName : Nat → Bool) (index : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if index >= input.count then none else
      let kind := (input.get index).kind
      if kind == .at then
        (PrimaryConstructorHeader.annotationRange input index).bind fun annotation =>
          findHead input isLabelName annotation.endIndex fuel
      else
        let next := (input.get (index + 1)).kind
        if kind == .modifier || (kind == .enumKeyword && index + 1 < input.count && next != .classKeyword) then
          findHead input isLabelName (index + 1) fuel
        else if isLabelName index && next == .at then none
        else some index

def nameIndex (input : Input) (index : Nat) : Option Nat :=
  match (input.get index).kind with
  | .classKeyword | .objectKeyword | .typeAliasKeyword => some (index + 1)
  | .enumKeyword =>
    if (input.get (index + 1)).kind == .classKeyword then some (index + 2) else none
  | _ => none

def scan (count : Nat) (read : Nat → Token) (start : Nat) : Option Head := do
  let input : Input := ⟨count, fun index => if index < count then (read index).lex else {}⟩
  let index ← findHead input (fun index => (read index).labelName) start (count - start)
  let hasName := (nameIndex input index).any (fun name => name < count && (read name).declarationName)
  return ⟨index, hasName⟩

end ParserProofs.LocalNominalHeader
