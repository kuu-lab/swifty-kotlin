/-
Record-shaped JVM scalar constant selection for the generated word binding.

The byte array input carries the receiver fully qualified name and the
member name in one self-describing frame:

- 4 bytes big-endian component count `n`,
- then `n` components, each a 4-byte big-endian length followed by that
  many UTF-8 bytes,
- then the remaining bytes, which are the member name.

Length-prefix framing is injective for every input, so byte-exact matching
inside Lean never confuses component boundaries, even for backticked
identifiers containing separator-like characters. The companion stripping,
qualified-name matching and constant selection all happen in
`ParserProofs.JVMScalarConstant`; this wrapper only decodes the frame and
encodes the plan. A malformed frame cannot be a constant, so it decodes
to the empty answer.

Output words: `form` (0 = no constant, 1 = int32, 2 = long64, 3 = float32,
4 = double64), `typeTag` (the primitive tags shared with
`Runtime.JVMNumericConversion`), and the raw constant `bits`.
-/
import ParserProofs.JVMScalarConstant

namespace ParserProofs.Runtime.JVMScalarConstant

open ParserProofs.JVMScalarConstant

structure Input where
  bytes : ByteArray
  nonUserOrigin : Bool

structure Result where
  form : UInt8
  typeTag : UInt8
  bits : UInt64
  deriving DecidableEq

/-- Big-endian unsigned 32-bit read at the head of the byte list. -/
def readU32BE : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest =>
    some (b0.toNat * 16777216 + b1.toNat * 65536 + b2.toNat * 256 + b3.toNat, rest)
  | _ => none

/-- Read `count` length-prefixed components, returning them in order with
the unconsumed tail. -/
def readComponents (count : Nat) (bytes : List UInt8) : Option (List (List UInt8) × List UInt8) :=
  match count with
  | 0 => some ([], bytes)
  | count + 1 =>
    match readU32BE bytes with
    | none => none
    | some (size, rest) =>
      if rest.length < size then none
      else
        let component := rest.take size
        match readComponents count (rest.drop size) with
        | none => none
        | some (components, tail) => some (component :: components, tail)
termination_by count

/-- Decode the frame into the receiver components and the member name. -/
def decodeFrame (bytes : List UInt8) : Option (List (List UInt8) × List UInt8) :=
  match readU32BE bytes with
  | none => none
  | some (count, rest) =>
    match readComponents count rest with
    | none => none
    | some (components, member) => some (components, member)

def formTag : Form → UInt8
  | .int32 => 1
  | .long64 => 2
  | .float32 => 3
  | .double64 => 4

/-- Primitive tags shared with `Runtime.JVMNumericConversion.decodeKind`. -/
def primitiveTag : Primitive → UInt8
  | .int => 0
  | .long => 1
  | .float => 2
  | .double => 3
  | .byte => 5
  | .short => 6
  | .char => 7
  | .uint => 8
  | .ulong => 9
  | .ubyte => 10
  | .ushort => 11

-- @describe word
def run (input : Input) : Result :=
  match decodeFrame input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (components, member) =>
    match selectConstant components member input.nonUserOrigin with
    | some plan => ⟨formTag plan.form, primitiveTag plan.type, plan.bits⟩
    | none => ⟨0, 0, 0⟩

end ParserProofs.Runtime.JVMScalarConstant
