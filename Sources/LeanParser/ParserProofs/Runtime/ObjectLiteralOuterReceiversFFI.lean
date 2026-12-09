import ParserProofs.ObjectLiteralOuterReceivers

namespace ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI

open ParserProofs.ObjectLiteralOuterReceivers

@[extern "kswiftk_lean_object_outer_read"]
opaque read (context : USize) (operation : UInt8) (value : UInt32) : IO UInt64

@[extern "kswiftk_lean_object_outer_emit"]
opaque emit (context : USize) (kind : UInt8) (value : UInt32) : IO Unit

private def decodeSymbol (value : UInt64) : Option UInt32 :=
  if value.toNat < UInt32.size then some (UInt32.ofNat value.toNat) else none

private def readRow (context : USize) (operation : UInt8) (owner : UInt32) : IO (List UInt32) := do
  let count ← read context operation owner
  let mut row := []
  for index in [:count.toNat] do
    let value ← read context 4 (UInt32.ofNat index)
    row := UInt32.ofNat value.toNat :: row
  return row.reverse

@[export kswiftk_lean_object_outer_compute]
def compute (context : USize) (enclosing implicit : UInt64) : IO Unit := do
  let graph : ReadGraph IO := {
    facts := fun symbol => do
      let flags ← read context 0 symbol
      return ⟨flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0, flags &&& 8 != 0⟩
    parent := fun symbol => decodeSymbol <$> read context 1 symbol
    supertypes := readRow context 2
    registeredChildren := readRow context 3
  }
  let write : CaptureKind → UInt32 → IO Unit := fun kind symbol => emit context (match kind with
    | .outerClass => 0
    | .immutableProperty => 1
    | .mutableProperty => 2) symbol
  plan graph write (decodeSymbol enclosing) (decodeSymbol implicit)

end ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI
