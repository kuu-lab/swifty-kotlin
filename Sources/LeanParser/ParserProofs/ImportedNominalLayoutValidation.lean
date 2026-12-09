import ParserProofs.LayoutKeySlots

namespace ParserProofs.ImportedNominalLayoutValidation

open ParserProofs.JSONRPCFrame (ByteInput byteSeq3)
open ParserProofs.LayoutKeySlots (atSign parseSlotInteger)

def validIndex (bytes : ByteInput) (start finish maximum : Nat) : Bool :=
  match parseSlotInteger bytes start finish with
  | .failure => false
  | .value index => index >= 0 && index.natAbs <= maximum

def validEntry (bytes : ByteInput) (finish count maximum : Nat)
    (lastAt : Option Nat) : Bool :=
  count < maximum && (lastAt.all fun atIndex => validIndex bytes (atIndex + 1) finish maximum)

def scanSlots (bytes : ByteInput) (separator : UInt8) (maximum : Nat)
    (index entryStart count : Nat) (lastAt : Option Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if index >= bytes.size then
      index == entryStart || validEntry bytes index count maximum lastAt
    else
      let byte := bytes.read index
      if byte == separator then
        if index == entryStart then
          scanSlots bytes separator maximum (index + 1) (index + 1) count none fuel
        else if validEntry bytes index count maximum lastAt then
          scanSlots bytes separator maximum (index + 1) (index + 1) (count + 1) none fuel
        else
          false
      else
        let lastAt := if byte == atSign then some index else lastAt
        scanSlots bytes separator maximum (index + 1) entryStart count lastAt fuel

def validateSlots (bytes : ByteInput) (allowsV2 : Bool) (maximum : Nat) : Bool :=
  let v2 := allowsV2 && byteSeq3 bytes 0 0x76 0x32 0x3A
  let start := if v2 then 3 else 0
  let separator : UInt8 := if v2 then 0x7C else 0x2C
  scanSlots bytes separator maximum start start 0 none (bytes.size - start + 1)

end ParserProofs.ImportedNominalLayoutValidation
