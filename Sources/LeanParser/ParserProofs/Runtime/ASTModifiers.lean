/-
Record-shaped AST modifier diagnostics for the generated scan binding.
The first input word is the site code; the rest are modifier codes.
Diagnostics are flattened (index, kind, partnerIndex) triples in the trailing array.
-/
import ParserProofs.ASTModifiers

namespace ParserProofs.Runtime.ASTModifiers

open ParserProofs.ASTModifiers

structure Input where
  words : Array UInt64
  site : UInt64

structure Result where
  status : UInt64
  triples : Array UInt64

private def decodeSite : UInt64 → Option Site
  | 0 => some (.local false)
  | 1 => some (.local true)
  | 2 => some (.parameter .function)
  | 3 => some (.parameter .inlineFunction)
  | 4 => some (.parameter .primaryParameter)
  | 5 => some (.parameter .primaryProperty)
  | 6 => some (.parameter .secondaryConstructor)
  | 7 => some (.parameter .setter)
  | 8 => some .localInterface
  | _ => none

private def encodeKind : DiagnosticKind → UInt64 × UInt64
  | .repeated => (0, 0)
  | .localInapplicable => (1, 0)
  | .immutableLateinit => (2, 0)
  | .valVar => (3, 0)
  | .setterVararg => (4, 0)
  | .inlineOnly => (5, 0)
  | .abstractProperty => (6, 0)
  | .parameterInapplicable => (7, 0)
  | .conflict partnerIndex => (8, UInt64.ofNat partnerIndex)
  | .localInterfaceFunctionInapplicable => (9, 0)
  | .localInterfaceClassInapplicable => (10, 0)
  | .localInterfaceInapplicable => (11, 0)

private def decodeModifiers (words : Array UInt64) : Option (List Modifier) :=
  words.toList.mapM fun w =>
    let code := w.toNat
    if valid : code < 31 then some ⟨code, valid⟩ else none

-- @describe word
def run (input : Input) : Result :=
  match decodeSite input.site, decodeModifiers input.words with
  | some site, some modifiers =>
    let diagnostics := plan site modifiers
    ⟨0, (diagnostics.flatMap fun diagnostic =>
      let (kind, partnerIndex) := encodeKind diagnostic.kind
      [UInt64.ofNat diagnostic.index, kind, partnerIndex]).toArray⟩
  | _, _ => ⟨1, #[]⟩

end ParserProofs.Runtime.ASTModifiers
