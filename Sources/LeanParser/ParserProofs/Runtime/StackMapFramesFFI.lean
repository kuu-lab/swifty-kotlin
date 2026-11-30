import ParserProofs.StackMapFrames

set_option warningAsError true

namespace ParserProofs.Runtime.StackMapFramesFFI

@[extern "kswiftk_lean_stackmap_read_pc"]
opaque readPC (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_stackmap_write_frame"]
opaque writeFrame (context : USize) (pc delta : UInt64) : IO Unit

def readInput (context : USize) (count : Nat) : IO (List Nat) := do
  let mut pcs : List Nat := []
  for index in List.range count do
    pcs := (readPC context (UInt64.ofNat index)).toNat :: pcs
  return pcs.reverse

def writeFrames (context : USize) (frames : List ParserProofs.StackMapFrames.FrameDelta) : IO Unit := do
  for frame in frames do
    writeFrame context (UInt64.ofNat frame.pc) (UInt64.ofNat frame.delta)

def run (context : USize) (count : UInt64) : IO UInt64 := do
  let pcs ← readInput context count.toNat
  let encoded := ParserProofs.StackMapFrames.encodeFrames pcs
  writeFrames context encoded
  return UInt64.ofNat encoded.length

@[export kswiftk_lean_stackmap_frames_compute]
def compute (context : USize) (count : UInt64) : IO UInt64 :=
  run context count

end ParserProofs.Runtime.StackMapFramesFFI
