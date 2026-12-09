import ParserProofs.RuntimeObjectDiscovery

set_option warningAsError true

namespace ParserProofs.Runtime.RuntimeObjectDiscoveryFFI

open ParserProofs.RuntimeObjectDiscovery

@[extern "kswiftk_lean_word_plan_read_input"]
opaque rdReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque rdWriteOutput (context : USize) (index value : UInt64) : IO Unit

private abbrev RDReader := ReaderT (Array UInt64) (StateT Nat Option)

private def rdWord : RDReader UInt64 := do
  let words ← read
  let cursor ← get
  let value ← words[cursor]?
  set (cursor + 1)
  return value

private def rdBytes : RDReader RDPath := do
  let count := (← rdWord).toNat
  let words ← read
  let cursor ← get
  guard (count ≤ words.size - cursor)
  let mut bytes := Array.mkEmpty count
  for _ in [0:count] do
    let byteWord ← rdWord
    guard (byteWord.toNat <= 255)
    bytes := bytes.push byteWord.toUInt8
  return bytes.toList

private def rdPaths : RDReader (List RDPath) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    reversed := (← rdBytes) :: reversed
  return reversed.reverse

private def rdNamedPaths : RDReader (List RDNamedPath) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    let name ← rdBytes
    let path ← rdBytes
    reversed := ⟨name, path⟩ :: reversed
  return reversed.reverse

private def rdABI : RDReader RDABIEvidence := do
  let primary ← rdPaths
  let secondary ← rdPaths
  let flat ← rdNamedPaths
  return ⟨primary, secondary, flat⟩

private def rdProductDirectories : RDReader (List RDProductDirectoryEvidence) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    let name ← rdBytes
    let objects ← rdPaths
    let abi ← rdABI
    reversed := ⟨name, objects, abi⟩ :: reversed
  return reversed.reverse

private def rdRoot : RDReader RDSearchRootEvidence := do
  let directObjects ← rdPaths
  let directABI ← rdABI
  let productDirectories ← rdProductDirectories
  return ⟨directObjects, directABI, productDirectories⟩

private def rdRoots : RDReader (List RDSearchRootEvidence) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    reversed := (← rdRoot) :: reversed
  return reversed.reverse

private def rdInputReader : RDReader RDInput := do
  let roots ← rdRoots
  let flag ← rdWord
  if flag == 0 then
    return ⟨roots, false, [], ⟨[], [], []⟩⟩
  else if flag == 1 then
    let wholeModuleObjects ← rdNamedPaths
    let wholeModuleABI ← rdABI
    return ⟨roots, true, wholeModuleObjects, wholeModuleABI⟩
  else
    failure

def rdParseInput (words : Array UInt64) : Option RDInput := do
  let (parsed, cursor) ← (rdInputReader.run words).run 0
  guard (cursor == words.size)
  return parsed

def rdEncodePath (path : RDPath) : List UInt64 :=
  UInt64.ofNat path.length :: path.map fun byte => UInt64.ofNat byte.toNat

def rdEncodePaths (paths : List RDPath) : List UInt64 :=
  UInt64.ofNat paths.length :: paths.flatMap rdEncodePath

def rdEncodePlan (paths : List RDPath) : List UInt64 :=
  rdEncodePaths paths

def rdReadAll (context : USize) (count : Nat) : IO (Array UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (rdReadInput context index.toUInt64)
  return words

def rdWriteWords (context : USize) (words : List UInt64) : IO Unit := do
  for pair in words.zipIdx do
    rdWriteOutput context (UInt64.ofNat pair.2) pair.1

@[export kswiftk_lean_runtime_object_discovery_compute]
def rdCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← rdReadAll context inputCount.toNat
  match rdParseInput input with
  | none => return failure
  | some parsed =>
    let encoded := rdEncodePlan (rdPlan parsed)
    rdWriteWords context encoded
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.RuntimeObjectDiscoveryFFI
