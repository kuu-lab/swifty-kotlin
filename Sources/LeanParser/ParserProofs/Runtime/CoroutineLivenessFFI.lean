import ParserProofs.CoroutineLiveness

set_option warningAsError true

namespace ParserProofs.Runtime.CoroutineLivenessFFI

@[extern "kswiftk_lean_liveness_successor_count"]
opaque successorCount (context instruction : USize) : USize

@[extern "kswiftk_lean_liveness_successor_at"]
opaque successorAt (context instruction ordinal : USize) : USize

@[extern "kswiftk_lean_liveness_use_count"]
opaque useCount (context instruction : USize) : USize

@[extern "kswiftk_lean_liveness_use_at"]
opaque useAt (context instruction ordinal : USize) : USize

@[extern "kswiftk_lean_liveness_def_count"]
opaque defCount (context instruction : USize) : USize

@[extern "kswiftk_lean_liveness_def_at"]
opaque defAt (context instruction ordinal : USize) : USize

@[extern "kswiftk_lean_liveness_write_word"]
opaque writeWord (context instruction wordIndex : USize) (word : UInt64) (isOut : USize) : IO Unit

def readRow (context instruction : USize)
    (count : USize → USize → USize)
    (read : USize → USize → USize → USize) : Array Nat :=
  (Array.range (count context instruction).toNat).map fun ordinal =>
    (read context instruction ordinal.toUSize).toNat

def readMask (context instruction variableCount : USize)
    (count : USize → USize → USize)
    (read : USize → USize → USize → USize) : Array Bool :=
  let size := variableCount.toNat
  (Array.range (count context instruction).toNat).foldl (fun mask ordinal =>
    let value := (read context instruction ordinal.toUSize).toNat
    if value < size then mask.setIfInBounds value true else mask
  ) (Array.replicate size false)

def readProgram (context instructionCount variableCount : USize) : ParserProofs.CoroutineLiveness.Program :=
  let instructionIndices := Array.range instructionCount.toNat
  {
    instructionCount := instructionCount.toNat
    variableCount := variableCount.toNat
    successors := instructionIndices.map fun instruction =>
      readRow context instruction.toUSize successorCount successorAt
    uses := instructionIndices.map fun instruction =>
      readMask context instruction.toUSize variableCount useCount useAt
    defs := instructionIndices.map fun instruction =>
      readMask context instruction.toUSize variableCount defCount defAt
  }

def outputWord (state : Array (Array Bool)) (instruction wordIndex variableCount : Nat) : UInt64 := Id.run do
  let mut bits := 0
  for offset in [:64] do
    let value := wordIndex * 64 + offset
    if value < variableCount && ParserProofs.CoroutineLiveness.stateBit state instruction value then
      bits := bits + 2 ^ offset
  return UInt64.ofNat bits

def run (context instructionCount variableCount : USize) : IO UInt64 := do
  let program := readProgram context instructionCount variableCount
  let liveIn := ParserProofs.CoroutineLiveness.solve program
  let liveOut := ParserProofs.CoroutineLiveness.liveOutState program liveIn
  for instruction in [:instructionCount.toNat] do
    for wordIndex in [:((variableCount.toNat + 63) / 64)] do
      let liveInWord := outputWord liveIn instruction wordIndex variableCount.toNat
      let liveOutWord := outputWord liveOut instruction wordIndex variableCount.toNat
      if liveInWord != 0 then
        writeWord context instruction.toUSize wordIndex.toUSize liveInWord 0
      if liveOutWord != 0 then
        writeWord context instruction.toUSize wordIndex.toUSize liveOutWord 1
  return 1

@[export kswiftk_lean_coroutine_liveness_compute]
def compute (context instructionCount variableCount : USize) : IO UInt64 :=
  run context instructionCount variableCount

end ParserProofs.Runtime.CoroutineLivenessFFI
