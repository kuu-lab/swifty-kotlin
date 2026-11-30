import ParserProofs.LEB128

set_option warningAsError true

namespace ParserProofs.Runtime.LEB128FFI

@[extern "kswiftk_lean_leb128_write_bytes"]
opaque writeBytes (context : USize)
    (b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 : UInt32) (count : UInt64) : IO Unit

def signedValue (bits : UInt64) : Int :=
  let unsigned := bits.toNat
  if unsigned < 2^63 then unsigned else unsigned - 2^64

theorem signedValueInInt64Range (bits : UInt64) :
    -(2^63) ≤ signedValue bits ∧ signedValue bits < 2^63 := by
  have upper : bits.toNat < 2^64 := UInt64.toNat_lt bits
  unfold signedValue
  by_cases positive : bits.toNat < 2^63
  · simp [positive]
    omega
  · simp [positive]
    omega

def byteAt (bytes : List Nat) (index : Nat) : UInt32 :=
  UInt32.ofNat (bytes.getD index 0)

def writeEncoded (context : USize) (bytes : List Nat) : IO UInt64 := do
  writeBytes context
    (byteAt bytes 0) (byteAt bytes 1) (byteAt bytes 2) (byteAt bytes 3) (byteAt bytes 4)
    (byteAt bytes 5) (byteAt bytes 6) (byteAt bytes 7) (byteAt bytes 8) (byteAt bytes 9)
    (UInt64.ofNat bytes.length)
  return UInt64.ofNat bytes.length

def runUnsigned (context : USize) (value : UInt64) : IO UInt64 :=
  writeEncoded context (ParserProofs.LEB128.encodeUnsigned value.toNat)

def runSigned (context : USize) (bits : UInt64) : IO UInt64 :=
  writeEncoded context (ParserProofs.LEB128.encodeSigned (signedValue bits))

@[export kswiftk_lean_leb128_unsigned_compute]
def computeUnsigned (context : USize) (value : UInt64) : IO UInt64 :=
  runUnsigned context value

@[export kswiftk_lean_leb128_signed_compute]
def computeSigned (context : USize) (bits : UInt64) : IO UInt64 :=
  runSigned context bits

end ParserProofs.Runtime.LEB128FFI
