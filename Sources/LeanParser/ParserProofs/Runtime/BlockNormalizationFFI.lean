import ParserProofs.BlockNormalization

set_option warningAsError true

namespace ParserProofs.Runtime.BlockNormalizationFFI

@[extern "kswiftk_lean_blocknorm_read_kind"]
opaque readKind (context : USize) (index : UInt64) : UInt8

@[extern "kswiftk_lean_blocknorm_write_entry"]
opaque writeEntry (context : USize) (entry : UInt64) : IO Unit

def decodeKind (byte : UInt8) : ParserProofs.BlockNormalization.InstructionKind :=
  match byte.toNat with
  | 0 => .beginBlock
  | 1 => .endBlock
  | 2 => .returnUnit
  | 3 => .returnValue
  | _ => .other

def readInput (context : USize) (count : Nat) : IO (List ParserProofs.BlockNormalization.InstructionKind) := do
  let mut instructions := []
  for index in List.range count do
    instructions := decodeKind (readKind context (UInt64.ofNat index)) :: instructions
  return instructions.reverse

def outputEntries (instructions : List ParserProofs.BlockNormalization.InstructionKind) : List Nat :=
  let indexed := (instructions.zipIdx.filter (fun pair =>
    !ParserProofs.BlockNormalization.isBlock pair.1)).map (fun pair => pair.2 + 1)
  if ParserProofs.BlockNormalization.terminates (ParserProofs.BlockNormalization.kept instructions) then
    indexed
  else
    indexed ++ [0]

def run (context : USize) (count : UInt64) : IO UInt64 := do
  let instructions ← readInput context count.toNat
  let entries := outputEntries instructions
  for entry in entries do
    writeEntry context (UInt64.ofNat entry)
  return UInt64.ofNat entries.length

@[export kswiftk_lean_blocknorm_compute]
def compute (context : USize) (count : UInt64) : IO UInt64 :=
  run context count

end ParserProofs.Runtime.BlockNormalizationFFI
