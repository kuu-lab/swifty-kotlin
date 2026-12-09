import ParserProofs.ASTModifiers

namespace ParserProofs.Runtime.ASTModifiersFFI

open ASTModifiers

@[extern "kswiftk_lean_ast_modifiers_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_ast_modifiers_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

def decodeSite : UInt64 → Option Site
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

def encodeKind : DiagnosticKind → UInt64 × UInt64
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

@[export kswiftk_lean_ast_modifiers_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount == 0 then
    return failure
  let some site := decodeSite (readWord context 0) | return failure
  let mut modifiers : List Modifier := []
  for index in [1:inputCount.toNat] do
    let code := (readWord context (UInt64.ofNat index)).toNat
    if valid : code < 31 then
      modifiers := ⟨code, valid⟩ :: modifiers
    else
      return failure
  let diagnostics := plan site modifiers.reverse
  for diagnostic in diagnostics do
    let (kind, partnerIndex) := encodeKind diagnostic.kind
    writeWord context (UInt64.ofNat diagnostic.index)
    writeWord context kind
    writeWord context partnerIndex
  return UInt64.ofNat (3 * diagnostics.length)

end ParserProofs.Runtime.ASTModifiersFFI
