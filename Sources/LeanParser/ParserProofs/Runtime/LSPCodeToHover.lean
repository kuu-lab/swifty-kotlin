set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.LSPCodeActionSourceRoute

inductive SourceCodeActionRoute where
  | none
  | explicitEdits
  | insertOverride
  | removeConst
  deriving DecidableEq

def select (hasExplicitEdits : Bool) (diagnosticCode : String) : SourceCodeActionRoute :=
  if hasExplicitEdits then .explicitEdits
  else if diagnosticCode == "KSWIFTK-SEMA-OVERRIDE" then .insertOverride
  else if diagnosticCode == "KSWIFTK-SEMA-0080" then .removeConst
  else .none

structure Input where
  code : ByteArray
  hasExplicitEdits : Bool

structure Result where
  route : SourceCodeActionRoute

-- @describe word ParserProofs.Runtime.LSPCodeActionSourceRoute.run
def run (input : Input) : Result :=
  ⟨select input.hasExplicitEdits ((String.fromUTF8? input.code).getD "")⟩

end ParserProofs.Runtime.LSPCodeActionSourceRoute
end

section
namespace ParserProofs.Runtime.LSPHoverMarkdown

def render (symbolName kindLabel typeName : Option String) : Option String := do
  let signature ← match symbolName, typeName with
    | some name, some type => some (name ++ ": " ++ type)
    | some name, none => some name
    | none, type => type
  let footer := kindLabel.map (fun kind => "\n\n" ++ kind) |>.getD ""
  return "```kotlin\n" ++ signature ++ "\n```" ++ footer

structure Input where
  bytes : ByteArray
  nameLength : Option UInt64
  kindLength : Option UInt64
  typeLength : Option UInt64

structure Result where
  present : Bool
  markdown : Array UInt64

private def decode (bytes : ByteArray) (start : Nat) (length : Option UInt64) :
    Option (Option String × Nat) := do
  let some length := length | return (none, start)
  let stop := start + length.toNat
  guard (stop <= bytes.size)
  let text ← String.fromUTF8? (bytes.extract start stop)
  return (some text, stop)

private def renderInput (input : Input) : Option String := do
  let (name, afterName) ← decode input.bytes 0 input.nameLength
  let (kind, afterKind) ← decode input.bytes afterName input.kindLength
  let (type, afterType) ← decode input.bytes afterKind input.typeLength
  guard (afterType == input.bytes.size)
  render name kind type

-- @describe word ParserProofs.Runtime.LSPHoverMarkdown.run
def run (input : Input) : Result :=
  match renderInput input with
  | none => ⟨false, #[]⟩
  | some markdown => ⟨true, markdown.toUTF8.data.map fun byte => UInt64.ofNat byte.toNat⟩

end ParserProofs.Runtime.LSPHoverMarkdown
end
