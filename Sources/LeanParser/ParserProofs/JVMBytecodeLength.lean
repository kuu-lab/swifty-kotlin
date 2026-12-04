set_option warningAsError true

namespace ParserProofs.JVMBytecodeLength

def byteAt (bytes : List UInt8) (index : Nat) : Option UInt8 := bytes[index]?

def inRanges (value : Nat) (ranges : List (Nat × Nat)) : Bool :=
  ranges.any fun range => value >= range.1 && value <= range.2

def fixedLength (opcode : Nat) : Option Nat :=
  if inRanges opcode [(0x00,0x0F),(0x1A,0x35),(0x3B,0x83),(0x85,0x98),(0xAC,0xB1),(0xBE,0xBF),(0xC2,0xC3)] then some 1
  else if inRanges opcode [(0x10,0x10),(0x12,0x12),(0x15,0x19),(0x36,0x3A),(0xA9,0xA9),(0xBC,0xBC)] then some 2
  else if inRanges opcode [(0x11,0x11),(0x13,0x14),(0x84,0x84),(0x99,0xA8),(0xB2,0xB8),(0xBB,0xBB),(0xBD,0xBD),(0xC0,0xC1),(0xC6,0xC7)] then some 3
  else if opcode == 0xC5 then some 4
  else if inRanges opcode [(0xB9,0xBA),(0xC8,0xC9)] then some 5
  else none

def bigEndianUInt32 (bytes : List UInt8) (position : Nat) : Option Nat := do
  let b0 ← byteAt bytes position
  let b1 ← byteAt bytes (position + 1)
  let b2 ← byteAt bytes (position + 2)
  let b3 ← byteAt bytes (position + 3)
  some (b0.toNat * 16777216 + b1.toNat * 65536 + b2.toNat * 256 + b3.toNat)

def signedCount (unsigned : Nat) : Int :=
  if unsigned >= 2147483648 then Int.ofNat unsigned - 4294967296 else Int.ofNat unsigned

def signedUInt32 (bytes : List UInt8) (position : Nat) : Option Int :=
  (bigEndianUInt32 bytes position).map signedCount

def lengthOf (bytes : List UInt8) (pc : Nat) : Option Nat := do
  let opcodeByte ← byteAt bytes pc
  let opcode := opcodeByte.toNat
  let length ←
    match fixedLength opcode with
    | some length => some length
    | none =>
      if opcode == 0xC4 then
        let modified ← byteAt bytes (pc + 1)
        some (if modified == 0x84 then 6 else 4)
      else if opcode == 0xAA then
        let base := (pc + 4) / 4 * 4
        let low ← signedUInt32 bytes (base + 4)
        let high ← signedUInt32 bytes (base + 8)
        if high < low then none
        else
          let count := high - low + 1
          if count ≤ 0 then none
          else some (base + 12 + count.toNat * 4 - pc)
      else if opcode == 0xAB then
        let base := (pc + 4) / 4 * 4
        let pairs ← signedUInt32 bytes (base + 4)
        if pairs < 0 then none
        else some (base + 8 + pairs.toNat * 8 - pc)
      else none
  if pc + length <= bytes.length then some length else none

theorem fixed_opcode_lengths :
    lengthOf [0x00] 0 = some 1 ∧ lengthOf [0x10, 0] 0 = some 2 ∧
    lengthOf [0xB8, 0, 0] 0 = some 3 ∧ lengthOf [0xC5, 0, 0, 0] 0 = some 4 ∧
    lengthOf [0xBA, 0, 0, 0, 0] 0 = some 5 := by native_decide

theorem wide_opcode_lengths :
    lengthOf [0xC4, 0x15, 0, 0] 0 = some 4 ∧
    lengthOf [0xC4, 0x84, 0, 0, 0, 0] 0 = some 6 := by native_decide

theorem tableswitch_alignment_and_count :
    lengthOf [0xAA, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0] 0 = some 24 ∧
    lengthOf [0, 0xAA, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0] 1 = some 19 := by native_decide

theorem lookupswitch_pairs :
    lengthOf [0xAB, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] 0 = some 28 := by native_decide

theorem malformed_inputs_are_rejected :
    lengthOf [0xAA, 0, 0] 0 = none ∧ lengthOf [0xFF] 0 = none ∧
    lengthOf [0xB8, 0] 0 = none ∧ lengthOf [0xAB, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF] 0 = none := by native_decide

end ParserProofs.JVMBytecodeLength
