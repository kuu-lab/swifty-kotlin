import ParserProofs.CoroutineReachability

/-!
Graph model for imported lambda capture collection.

Swift decodes each serialized body once and supplies the body-to-body reference
edges discovered while scanning it, the get/set signature references attributed
to each body, and the lexically available signature indexes. This file proves
that filtering the available indexes through graph reachability is exactly the
intersection with references in reachable bodies, and that the result preserves
the sorted duplicate-free canonical input order.
-/

namespace ParserProofs.KlibLambdaCaptures

structure CaptureEdge where
  source : Nat
  target : Nat
deriving DecidableEq

structure CaptureReference where
  body : Nat
  signature : Nat
deriving DecidableEq

abbrev Graph := ParserProofs.CoroutineReachability.Graph

private def addEdge (graph : Graph) (source target : Nat) : Graph :=
  if source < graph.size && target < graph.size then
    let row := graph[source]?.getD []
    if target ∈ row then graph else graph.setIfInBounds source (target :: row)
  else
    graph

/-- Node zero is an artificial root. Serialized body `n` is graph node `n + 1`,
so even body zero is distinct from the root. Edges are directional references
from the containing body to a nested function or initializer body. -/
def captureGraph (nodeCount root : Nat) (edges : List CaptureEdge) : Graph :=
  let base := Array.replicate nodeCount []
  let rooted := addEdge base 0 (root + 1)
  edges.foldl (fun graph edge => addEdge graph (edge.source + 1) (edge.target + 1)) rooted

private def captured (refs : List CaptureReference) (graph : Graph) (signature : Nat) : Bool :=
  refs.any fun ref => ref.signature == signature &&
    (ref.body + 1) ∈ ParserProofs.CoroutineReachability.blockOrder graph

/-- Canonical capture list. `available` is expected to be strictly ascending;
the production wrapper validates that shape before calling this model. -/
def captureSignatures (nodeCount root : Nat) (edges : List CaptureEdge)
    (refs : List CaptureReference) (available : List Nat) : List Nat :=
  available.filter fun signature => captured refs (captureGraph nodeCount root edges) signature

/-- The result is exactly the intersection of the available set with signatures
referenced by bodies reachable from the root body. Because membership is the
proved graph reachability closure, revisiting one body or following a cycle does
not add a second result or change the verdict for that body. -/
theorem mem_captureSignatures {nodeCount root : Nat} {edges : List CaptureEdge}
    {refs : List CaptureReference} {available : List Nat} {signature : Nat} :
    signature ∈ captureSignatures nodeCount root edges refs available ↔
      signature ∈ available ∧
        ∃ ref ∈ refs, ref.signature = signature ∧
          ParserProofs.CoroutineReachability.Reachable (captureGraph nodeCount root edges) (ref.body + 1) := by
  simp [captureSignatures, captured, ParserProofs.CoroutineReachability.mem_blockOrder]

theorem captureSignatures_sorted (nodeCount root : Nat) (edges : List CaptureEdge)
    (refs : List CaptureReference) (available : List Nat)
    (sorted : available.Pairwise (· < ·)) :
    (captureSignatures nodeCount root edges refs available).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist sorted

theorem captureSignatures_nodup (nodeCount root : Nat) (edges : List CaptureEdge)
    (refs : List CaptureReference) (available : List Nat)
    (sorted : available.Pairwise (· < ·)) :
    (captureSignatures nodeCount root edges refs available).Nodup :=
  (captureSignatures_sorted nodeCount root edges refs available sorted).imp Nat.ne_of_lt

example :
    captureSignatures 4 0
      [{ source := 0, target := 1 }, { source := 1, target := 0 }]
      [{ body := 1, signature := 7 }, { body := 1, signature := 3 }, { body := 0, signature := 5 }]
      [3, 5, 7, 9] = [3, 5, 7] := by
  native_decide

example :
    captureSignatures 3 0
      [{ source := 0, target := 0 }]
      [{ body := 0, signature := 4 }] [4] = [4] := by
  native_decide

end ParserProofs.KlibLambdaCaptures
