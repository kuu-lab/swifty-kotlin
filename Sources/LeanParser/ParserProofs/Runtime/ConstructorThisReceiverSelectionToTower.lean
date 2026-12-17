import ParserProofs.ConstructorThisReceivers

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.ConstructorThisReceiverSelection

structure ScanInput where
  compatibility : ByteArray

structure ScanResult where
  offset : UInt64

-- @describe word ParserProofs.Runtime.ConstructorThisReceiverSelection.run
def run (input : ScanInput) : ScanResult :=
  let selected := ParserProofs.ConstructorThisReceivers.firstCompatible input.compatibility.toList
  ⟨UInt64.ofNat (selected.getD input.compatibility.size)⟩

end ParserProofs.Runtime.ConstructorThisReceiverSelection
end

section
namespace ParserProofs.Runtime.ConstructorThisReceiverTower

open ParserProofs.ConstructorThisReceivers

structure ScanInput where
  types : Array UInt64
  errorType : UInt64
  implicitStackCount : UInt64

structure ScanResult where
  offsets : Array UInt64

private def absent : UInt64 := 0xffffffffffffffff

private def sourceAt (types : Array UInt64) (row : Nat) : Option ReceiverSource := do
  let offset := row * 2
  let type ← types[offset]?
  if type == absent then none
  else
    let companion := types.getD (offset + 1) absent
    some ⟨offset, type, if companion == absent then none else some companion⟩

-- @describe word ParserProofs.Runtime.ConstructorThisReceiverTower.run
def run (input : ScanInput) : ScanResult :=
  let source := sourceAt input.types
  let stackEnd := 2 + input.implicitStackCount.toNat
  let rowCount := input.types.size / 2
  if input.types.size % 2 != 0 || stackEnd > rowCount then ⟨#[]⟩
  else
    let thisReceiver := source 0
    let implicitReceiver := source 1
    let implicitStack := (List.range' 2 input.implicitStackCount.toNat).filterMap source
    let outerReceivers := (List.range' stackEnd (rowCount - stackEnd)).filterMap source
    ⟨(tower input.errorType thisReceiver implicitReceiver implicitStack outerReceivers).map UInt64.ofNat⟩

end ParserProofs.Runtime.ConstructorThisReceiverTower
end
