import ParserProofs.VerificationTypeTag

set_option warningAsError true

namespace ParserProofs.Runtime.VerificationTypeTagFFI

@[extern "kswiftk_lean_verification_type_tag_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_verification_type_tag_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def decodeKind (cell : UInt64) : ParserProofs.StackTypeKind :=
  match cell with
  | 0 => .intLike
  | 1 => .floatLike
  | 2 => .doubleLike
  | 3 => .longLike
  | _ => .referenceLike

def encodeTag (tag : ParserProofs.VerificationTag) : UInt64 × UInt64 :=
  match tag with
  | .top => (0, 0)
  | .uninitializedThis => (6, 0)
  | .uninitializedAt offset => (8, UInt64.ofNat offset)
  | .intTag => (1, 0)
  | .floatTag => (2, 0)
  | .doubleTag => (3, 0)
  | .longTag => (4, 0)
  | .objectTag => (7, 0)

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat != 4 then
    return (18446744073709551615 : UInt64)
  let isHandlerSlot := readInput context 0 != 0
  let uninitializedCell := readInput context 1
  let uninitialized := if uninitializedCell == (18446744073709551615 : UInt64) then none else some uninitializedCell.toNat
  let isThis := readInput context 2 != 0
  let kind := decodeKind (readInput context 3)
  let tag := ParserProofs.verificationTag isHandlerSlot uninitialized isThis kind
  let encoded := encodeTag tag
  writeOutput context 0 encoded.1
  writeOutput context 1 encoded.2
  return 2

@[export kswiftk_lean_verification_type_tag_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.VerificationTypeTagFFI
