/-
Record-shaped klib lambda capture scan for the generated binding. Input is
`[hasRoot, root, nodeCount, edgeCount, referenceCount, availableCount,
edge pairs..., reference pairs..., available...]`. Capture signatures are
emitted in the trailing array; hasRoot = 0 yields valid = 1 with an empty
array. Malformed input reports valid = 0.
-/
import ParserProofs.KlibLambdaCaptures

namespace ParserProofs.Runtime.KlibLambdaCaptures

open ParserProofs.KlibLambdaCaptures

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  captures : Array UInt64

private def readEdges (vals : Array UInt64) (cursor count nodeCount inputCount : Nat) :
    Option (List CaptureEdge × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count * 2 > inputCount - cursor then none
  else
    let rec go (next : Nat) (remaining : Nat) (edges : List CaptureEdge) : Option (List CaptureEdge × Nat) :=
      match remaining with
      | 0 => some (edges.reverse, next)
      | n + 1 =>
        let source := wordAt next
        let target := wordAt (next + 1)
        if source + 1 >= nodeCount || target + 1 >= nodeCount then none
        else
          let edge : CaptureEdge := { source := source, target := target }
          if edges.any fun existing => existing == edge then none
          else go (next + 2) n (edge :: edges)
    termination_by remaining
    go cursor count []

private def readReferences (vals : Array UInt64) (cursor count nodeCount inputCount : Nat) :
    Option (List CaptureReference × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count * 2 > inputCount - cursor then none
  else
    let rec go (next : Nat) (remaining : Nat) (refs : List CaptureReference) : Option (List CaptureReference × Nat) :=
      match remaining with
      | 0 => some (refs.reverse, next)
      | n + 1 =>
        let body := wordAt next
        let signature := wordAt (next + 1)
        if body + 1 >= nodeCount then none
        else go (next + 2) n (({ body := body, signature := signature } : CaptureReference) :: refs)
    termination_by remaining
    go cursor count []

private def readAvailable (vals : Array UInt64) (cursor count inputCount : Nat) :
    Option (List Nat × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count > inputCount - cursor then none
  else
    let rec go (next : Nat) (remaining : Nat) (previous : Option Nat) (available : List Nat) : Option (List Nat × Nat) :=
      match remaining with
      | 0 => some (available.reverse, next)
      | n + 1 =>
        let signature := wordAt next
        match previous with
        | some earlier =>
          if earlier < signature then go (next + 1) n (some signature) (signature :: available)
          else none
        | none => go (next + 1) n (some signature) (signature :: available)
    termination_by remaining
    go cursor count none []

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 6 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let hasRoot := wordAt 0
    let root := wordAt 1
    let nodeCount := wordAt 2
    let edgeCount := wordAt 3
    let referenceCount := wordAt 4
    let availableCount := wordAt 5
    if hasRoot > 1 || nodeCount == 0 then ⟨0, #[]⟩
    else if hasRoot == 1 && !(root + 1 < nodeCount) then ⟨0, #[]⟩
    else
      match readEdges vals 6 edgeCount nodeCount count with
      | none => ⟨0, #[]⟩
      | some (edges, afterEdges) =>
        match readReferences vals afterEdges referenceCount nodeCount count with
        | none => ⟨0, #[]⟩
        | some (refs, afterRefs) =>
          match readAvailable vals afterRefs availableCount count with
          | none => ⟨0, #[]⟩
          | some (available, afterAvailable) =>
            if afterAvailable != count then ⟨0, #[]⟩
            else if hasRoot == 0 then ⟨1, #[]⟩
            else
              ⟨1, ((captureSignatures nodeCount root edges refs available).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.KlibLambdaCaptures
