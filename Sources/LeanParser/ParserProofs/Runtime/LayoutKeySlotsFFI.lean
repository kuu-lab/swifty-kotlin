import ParserProofs.ImportedNominalLayoutValidation

set_option warningAsError true

namespace ParserProofs.Runtime.LayoutKeySlotsFFI

open ParserProofs.LayoutKeySlots
open ParserProofs.JSONRPCFrame

@[extern "kswiftk_lean_layout_key_slots_byte_at"]
opaque byteAt (buffer index : USize) : UInt8

def makeInput (buffer count : USize) : ByteInput :=
  ⟨count.toNat, fun index => byteAt buffer index.toUSize⟩

def reasonCode : SlotWarningReason → Nat
  | .missingAt => 1
  | .trailingAt => 2
  | .integerConversion => 3
  | .emptyKey => 4

def encodePair (pair : KeySlotPair) : Array Nat :=
  #[pair.keyStart, pair.keyEnd, if pair.negative then 1 else 0, pair.magnitude]

def encodeWarning (warning : KeySlotWarning) : Array Nat :=
  #[warning.entryStart, warning.entryEnd, reasonCode warning.reason]

def encodePairs (pairs : List KeySlotPair) : Array Nat := Id.run do
  let mut words := #[]
  for pair in pairs do
    for word in encodePair pair do
      words := words.push word
  return words

def encodeWarnings (warnings : List KeySlotWarning) : Array Nat := Id.run do
  let mut words := #[]
  for warning in warnings do
    for word in encodeWarning warning do
      words := words.push word
  return words

@[export kswiftk_lean_layout_key_slots_parse]
def parse (buffer count : USize) (separator : UInt8) : Array Nat :=
  let plan := parseKeySlots (makeInput buffer count) separator
  #[plan.pairs.length, plan.warnings.length] ++ encodePairs plan.pairs ++ encodeWarnings plan.warnings

@[export kswiftk_lean_imported_nominal_layout_validate]
def validate (buffer count maximum : USize) (kind : UInt8) : Bool :=
  let bytes := makeInput buffer count
  match kind with
  | 0 => ImportedNominalLayoutValidation.validIndex bytes 0 bytes.size maximum.toNat
  | 1 => ImportedNominalLayoutValidation.validateSlots bytes false maximum.toNat
  | 2 => ImportedNominalLayoutValidation.validateSlots bytes true maximum.toNat
  | _ => false

end ParserProofs.Runtime.LayoutKeySlotsFFI
