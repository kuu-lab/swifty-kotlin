/-
Record-shaped bundled stdlib package selection for the generated scan binding.
Word layout version 1: source path, candidate facts, then import facts. Paths
are lengths followed by interned-name words; candidates carry symbol validity,
and imports carry the Swift-computed receiver-owner match fact.
-/
import ParserProofs.BundledStdlibPackageSelection

namespace ParserProofs.Runtime.BundledStdlibPackageSelection

open ParserProofs.BundledStdlibPackageSelection

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt64
  kind : UInt64
  importIndexPlusOne : UInt64

private def readWord (words : Array UInt64) (pos : Nat) : Option (UInt64 × Nat) :=
  if pos < words.size then
    some (words.getD pos 0, pos + 1)
  else
    none

private def readPath (words : Array UInt64) (pos : Nat) : Option (NamePath × Nat) := do
  let (countWord, start) ← readWord words pos
  let count := countWord.toNat
  let finish := start + count
  if finish <= words.size then
    some ((List.range count).map fun offset => words.getD (start + offset) 0, finish)
  else
    none

private def readCandidates (words : Array UInt64) (pos : Nat) : Nat → Option (List CandidateFact × Nat)
  | 0 => some ([], pos)
  | remaining + 1 => do
    let (validWord, afterValid) ← readWord words pos
    if validWord > 1 then
      none
    else
      let (package, afterPackage) ← readPath words afterValid
      let (tail, finish) ← readCandidates words afterPackage remaining
      some ({ hasSymbol := validWord == 1, package := package } :: tail, finish)

private def readImports (words : Array UInt64) (pos : Nat) : Nat → Option (List ImportFact × Nat)
  | 0 => some ([], pos)
  | remaining + 1 => do
    let (path, afterPath) ← readPath words pos
    let (matchWord, afterMatch) ← readWord words afterPath
    if matchWord > 1 then
      none
    else
      let (tail, finish) ← readImports words afterMatch remaining
      some ({ path := path, receiverMatches := matchWord == 1 } :: tail, finish)

private def parseInput (words : Array UInt64) : Option PlanInput := do
  let (version, afterVersion) ← readWord words 0
  if version != 1 then
    none
  else
    let (sourcePackage, afterSource) ← readPath words afterVersion
    let (candidateCount, afterCandidateCount) ← readWord words afterSource
    let (candidates, afterCandidates) ← readCandidates words afterCandidateCount candidateCount.toNat
    let (importCount, afterImportCount) ← readWord words afterCandidates
    let (imports, finish) ← readImports words afterImportCount importCount.toNat
    if finish == words.size then
      some {
        sourcePackage := sourcePackage
        candidates := candidates
        imports := imports
      }
    else
      none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.words with
  | none => ⟨0, 0, 0⟩
  | some plan =>
    match choose plan with
    | .none => ⟨1, 0, 0⟩
    | .sourcePackage => ⟨1, 1, 0⟩
    | .directImport index => ⟨1, 2, UInt64.ofNat (index + 1)⟩
    | .parentImport index => ⟨1, 3, UInt64.ofNat (index + 1)⟩

end ParserProofs.Runtime.BundledStdlibPackageSelection
