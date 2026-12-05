import ParserProofs.RuntimeObjectDiscovery

set_option warningAsError true

namespace ParserProofs.Runtime.RuntimeObjectDiscoveryFFI

open ParserProofs.RuntimeObjectDiscovery

@[extern "kswiftk_lean_word_plan_read_input"]
opaque rdReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque rdWriteOutput (context : USize) (index value : UInt64) : IO Unit

def rdBytesAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

def rdParseBytes : List UInt64 → Option (RDPath × List UInt64)
  | [] => none
  | lengthWord :: rest =>
    let byteCount := lengthWord.toNat
    if rest.length < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if rdBytesAreValid byteWords then
        some (byteWords.map fun word => word.toUInt8, rest.drop byteCount)
      else
        none

def rdParsePaths : Nat → List UInt64 → List RDPath → Option (List RDPath × List UInt64)
  | 0, words, reversed => some (reversed.reverse, words)
  | count + 1, words, reversed => do
    let (path, rest) ← rdParseBytes words
    rdParsePaths count rest (path :: reversed)

def rdReadPaths (words : List UInt64) : Option (List RDPath × List UInt64) := do
  let countWord :: rest := words | none
  rdParsePaths countWord.toNat rest []

def rdParseNamedPaths : Nat → List UInt64 → List RDNamedPath → Option (List RDNamedPath × List UInt64)
  | 0, words, reversed => some (reversed.reverse, words)
  | count + 1, words, reversed => do
    let (name, rest) ← rdParseBytes words
    let (path, rest) ← rdParseBytes rest
    rdParseNamedPaths count rest (⟨name, path⟩ :: reversed)

def rdReadNamedPaths (words : List UInt64) : Option (List RDNamedPath × List UInt64) := do
  let countWord :: rest := words | none
  rdParseNamedPaths countWord.toNat rest []

def rdReadABI (words : List UInt64) : Option (RDABIEvidence × List UInt64) := do
  let (primary, rest) ← rdReadPaths words
  let (secondary, rest) ← rdReadPaths rest
  let (flat, rest) ← rdReadNamedPaths rest
  return (⟨primary, secondary, flat⟩, rest)

def rdParseProductDirectories : Nat → List UInt64 → List RDProductDirectoryEvidence →
    Option (List RDProductDirectoryEvidence × List UInt64)
  | 0, words, reversed => some (reversed.reverse, words)
  | count + 1, words, reversed => do
    let (name, rest) ← rdParseBytes words
    let (objects, rest) ← rdReadPaths rest
    let (abi, rest) ← rdReadABI rest
    rdParseProductDirectories count rest (⟨name, objects, abi⟩ :: reversed)

def rdReadProductDirectories (words : List UInt64) :
    Option (List RDProductDirectoryEvidence × List UInt64) := do
  let countWord :: rest := words | none
  rdParseProductDirectories countWord.toNat rest []

def rdReadRoot (words : List UInt64) : Option (RDSearchRootEvidence × List UInt64) := do
  let (directObjects, rest) ← rdReadPaths words
  let (directABI, rest) ← rdReadABI rest
  let (productDirectories, rest) ← rdReadProductDirectories rest
  return (⟨directObjects, directABI, productDirectories⟩, rest)

def rdParseRoots : Nat → List UInt64 → List RDSearchRootEvidence →
    Option (List RDSearchRootEvidence × List UInt64)
  | 0, words, reversed => some (reversed.reverse, words)
  | count + 1, words, reversed => do
    let (root, rest) ← rdReadRoot words
    rdParseRoots count rest (root :: reversed)

def rdReadRoots (words : List UInt64) : Option (List RDSearchRootEvidence × List UInt64) := do
  let countWord :: rest := words | none
  rdParseRoots countWord.toNat rest []

def rdParseInput (words : List UInt64) : Option RDInput := do
  let (roots, rest) ← rdReadRoots words
  let flag :: rest := rest | none
  match flag with
  | 0 =>
    if rest.isEmpty then
      return ⟨roots, false, [], ⟨[], [], []⟩⟩
    else
      none
  | 1 => do
    let (wholeModuleObjects, rest) ← rdReadNamedPaths rest
    let (wholeModuleABI, rest) ← rdReadABI rest
    if rest.isEmpty then
      return ⟨roots, true, wholeModuleObjects, wholeModuleABI⟩
    else
      none
  | _ => none

def rdEncodePath (path : RDPath) : List UInt64 :=
  UInt64.ofNat path.length :: path.map fun byte => UInt64.ofNat byte.toNat

def rdEncodePaths (paths : List RDPath) : List UInt64 :=
  UInt64.ofNat paths.length :: paths.flatMap rdEncodePath

def rdEncodePlan (paths : List RDPath) : List UInt64 :=
  rdEncodePaths paths

def rdReadAll (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (rdReadInput context index.toUInt64)
  return words.toList

def rdWriteWords (context : USize) : List UInt64 → Nat → IO Unit
  | [], _ => pure ()
  | word :: rest, index => do
    rdWriteOutput context index.toUInt64 word
    rdWriteWords context rest (index + 1)

@[export kswiftk_lean_runtime_object_discovery_compute]
def rdCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← rdReadAll context inputCount.toNat
  match rdParseInput input with
  | none => return failure
  | some parsed =>
    let encoded := rdEncodePlan (rdPlan parsed)
    rdWriteWords context encoded 0
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.RuntimeObjectDiscoveryFFI
