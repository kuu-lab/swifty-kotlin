import SemaProofs.QualifiedClassifierPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
/-
Word-encoded per-tier input for the inherited nested classifier walk,
shaped for the generated scan binding. The host invokes one scan per
hierarchy tier and threads the outcome forward, so lazy metadata loading
and per-owner lookups happen exactly for the owners the walk reaches.

Token layout (one word per value):
`[visitedCount, visited..., ownerCount, per-owner records...]`

Each owner record is:
`[ownerSymbol, superCount, (superSymbol, superKind)...,
  candidateCount, candidate...]`

Each candidate record is eight words:
`[symbol, kind, hasParent, parent, expect, hasActual, visibility, externallyAccessible]`

`hasParent` is 1 when the symbol table has a parent link and 0 otherwise;
`parent` carries the raw parent word and is meaningless when `hasParent`
is 0. Symbols travel as opaque sign-extended words so negative host symbol
values round-trip bit-exactly; the selection rule only compares them for
equality.

Output words layout:
`[foundCount, found..., nextCount, nextOwner..., visitedCount, visited...]`

Malformed input yields `valid = 0`, which the host treats as a bridge
failure rather than trusting a truncated tier.
-/

namespace ParserProofs.Runtime.InheritedNestedClassifiers

open ParserProofs.InheritedNestedClassifiers

structure ScanInput where
  tokens : Array UInt64

structure ScanResult where
  valid : UInt64
  words : Array UInt64
  deriving DecidableEq

def readNats (words : List Nat) (count : Nat) : Option (List Nat × List Nat) :=
  if words.length < count then
    none
  else
    some (words.take count, words.drop count)

def parseCandidate (words : List Nat) : Option (ClassifierCandidate × List Nat) :=
  match words with
  | symbol :: kind :: hasParent :: parent :: expect :: actual :: visibility :: accessible :: rest =>
    some (⟨symbol, kind,
            if hasParent == 0 then none else some parent,
            expect != 0, actual != 0, visibility, accessible != 0⟩, rest)
  | _ => none

def parseCandidates (words : List Nat) : Nat → Option (List ClassifierCandidate × List Nat)
  | 0 => pure ([], words)
  | count + 1 => do
    let (candidate, rest) ← parseCandidate words
    let (candidates, remainder) ← parseCandidates rest count
    pure (candidate :: candidates, remainder)

def parseSuper (words : List Nat) : Option ((Nat × Nat) × List Nat) :=
  match words with
  | superSymbol :: superKind :: rest => some ((superSymbol, superKind), rest)
  | _ => none

def parseSupers (words : List Nat) : Nat → Option (List (Nat × Nat) × List Nat)
  | 0 => pure ([], words)
  | count + 1 => do
    let (super, rest) ← parseSuper words
    let (supers, remainder) ← parseSupers rest count
    pure (super :: supers, remainder)

def parseOwner (words : List Nat) : Option (OwnerFacts × List Nat) := do
  match words with
  | ownerSymbol :: superCount :: rest =>
    let (supers, afterSupers) ← parseSupers rest superCount
    match afterSupers with
    | candidateCount :: afterCount => do
      let (candidates, remainder) ← parseCandidates afterCount candidateCount
      pure (⟨ownerSymbol, supers, candidates⟩, remainder)
    | _ => none
  | _ => none

def parseOwners (words : List Nat) : Nat → Option (List OwnerFacts × List Nat)
  | 0 => pure ([], words)
  | count + 1 => do
    let (owner, rest) ← parseOwner words
    let (owners, remainder) ← parseOwners rest count
    pure (owner :: owners, remainder)

def decodeInput (tokens : List Nat) : Option (List Nat × List OwnerFacts) := do
  match tokens with
  | visitedCount :: rest =>
    let (visited, afterVisited) ← readNats rest visitedCount
    match afterVisited with
    | ownerCount :: afterCount =>
      let (owners, remainder) ← parseOwners afterCount ownerCount
      match remainder with
      | [] => pure (visited, owners)
      | _ => none
    | _ => none
  | _ => none

def encodeOutcome (outcome : TierOutcome) : Array UInt64 :=
  let found := outcome.found.map UInt64.ofNat
  let nextOwners := outcome.nextOwners.map UInt64.ofNat
  let visited := outcome.visited.map UInt64.ofNat
  (([UInt64.ofNat found.length] ++ found) ++
    ([UInt64.ofNat nextOwners.length] ++ nextOwners) ++
      ([UInt64.ofNat visited.length] ++ visited)).toArray

-- @describe word ParserProofs.Runtime.InheritedNestedClassifiers.run
def run (input : ScanInput) : ScanResult :=
  match decodeInput (input.tokens.toList.map UInt64.toNat) with
  | some (visited, owners) =>
    let outcome := ParserProofs.InheritedNestedClassifiers.scanTier owners visited [] []
    ⟨1, encodeOutcome outcome⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.InheritedNestedClassifiers
end

section
section

/- Original module: NestedClassifierCompanionInvoke. -/

namespace ParserProofs.Runtime.NestedClassifierCompanionInvoke

open ParserProofs.NestedClassifierCompanionInvoke

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.NestedClassifierCompanionInvoke.run
def run (input : ScanInput) : ScanResult :=
  ⟨planWords input.words⟩

end ParserProofs.Runtime.NestedClassifierCompanionInvoke

end

section

/- Original module: QualifiedClassReference. -/

namespace ParserProofs.Runtime.QualifiedClassReference

open ParserProofs.QualifiedClassReference

structure ScanInput where
  bytes : ByteArray
  lookup : UInt64
  shadowed : UInt64

structure ScanResult where
  words : Array UInt64

private def decodeLookup : UInt64 → Option Lookup
  | 0 => some .scope
  | 1 => some .packagePath
  | 2 => some .classifierPath
  | _ => none

private def decodeCandidate : UInt8 → Option Candidate
  | 0 => some .ignored
  | 1 => some .package
  | 2 => some .classifier
  | 3 => some .value
  | 4 => some .blocker
  | _ => none

-- @describe word ParserProofs.Runtime.QualifiedClassReference.run
def run (input : ScanInput) : ScanResult :=
  match decodeLookup input.lookup, input.bytes.toList.mapM decodeCandidate with
  | some lookup, some candidates =>
    match decide lookup candidates (input.shadowed != 0) with
    | .lookupPackagePath => ⟨#[0, 0]⟩
    | .appendPackage => ⟨#[1, 0]⟩
    | .bindClassifier index => ⟨#[2, UInt64.ofNat index]⟩
    | .useValue => ⟨#[3, 0]⟩
    | .reject => ⟨#[4, 0]⟩
  | _, _ => ⟨#[]⟩

end ParserProofs.Runtime.QualifiedClassReference

end

section

/- Original module: TypeQualifierCallPath. -/

namespace ParserProofs.Runtime.TypeQualifierCallPath

open ParserProofs.TypeQualifierCallPath

structure PathInput where
  steps : Array UInt64

structure PathResult where
  accepted : Bool
  isQualified : Bool
  segmentStarts : Array UInt64

private def decodeStep (word : UInt64) : Option Step :=
  let hasTypeArguments := word &&& 4 != 0
  let hasValueArguments := word &&& 8 != 0
  let marked := word &&& 16 != 0
  match word &&& 3 with
  | 0 => some .name
  | 1 => some (.member hasTypeArguments hasValueArguments marked)
  | 2 => some (.call hasTypeArguments hasValueArguments marked)
  | _ => none

-- @describe word ParserProofs.Runtime.TypeQualifierCallPath.run
def run (input : PathInput) : PathResult :=
  match input.steps.toList.mapM decodeStep >>= plan with
  | none => ⟨false, false, #[]⟩
  | some result => ⟨true, result.isQualified, result.segmentStarts.map Nat.toUInt64⟩

end ParserProofs.Runtime.TypeQualifierCallPath

end
end
