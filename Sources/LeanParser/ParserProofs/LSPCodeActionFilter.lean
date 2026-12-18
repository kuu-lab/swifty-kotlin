import Std

namespace ParserProofs.LSPCodeActionFilter

structure Position where
  line : UInt64
  character : UInt64
  deriving BEq

structure Range where
  start : Position
  stop : Position
  deriving BEq

structure DiagnosticKey where
  range : Range
  code : UInt64
  deriving BEq

structure KindSelector where
  exact : List UInt64
  descendantPrefix : List UInt64

private def before (lhs rhs : Position) : Bool :=
  lhs.line < rhs.line || (lhs.line == rhs.line && lhs.character < rhs.character)

def requestRangeIsValid (request : Range) (documentEnd : Position) : Bool :=
  let zero : UInt64 := 0x8000000000000000
  request.start.line >= zero && request.start.character >= zero &&
    request.stop.line >= zero && request.stop.character >= zero &&
    !before request.stop request.start && !before documentEnd request.stop

def overlaps (lhs rhs : Range) : Bool :=
  !before lhs.stop rhs.start && !before rhs.stop lhs.start

def diagnosticMatches (request : Range) (context : List DiagnosticKey) (candidate : DiagnosticKey) : Bool :=
  overlaps candidate.range request && (context.isEmpty || context.contains candidate)

def kindMatches (only : List KindSelector) (kind : List UInt64) : Bool :=
  only.isEmpty || only.any (fun selector =>
    kind == selector.exact || selector.descendantPrefix.isPrefixOf kind)

def matchingIndices (keep : α → Bool) (candidates : List α) : List Nat :=
  (candidates.zipIdx.filter (fun (candidate, _) => keep candidate)).map Prod.snd

theorem matchingIndices_preserves_order (keep : α → Bool) (candidates : List α) :
    (matchingIndices keep candidates).Sublist (candidates.zipIdx.map Prod.snd) :=
  List.filter_sublist.map _

theorem overlaps_symm (lhs rhs : Range) : overlaps lhs rhs = overlaps rhs lhs := by
  simp only [overlaps, Bool.and_comm]

theorem overlaps_at_shared_endpoint (lhs rhs : Range)
    (touching : lhs.stop = rhs.start) (ordered : before rhs.stop lhs.start = false) :
    overlaps lhs rhs = true := by
  have shared : before rhs.start rhs.start = false := by simp [before]
  simp [overlaps, touching, ordered, shared]

end ParserProofs.LSPCodeActionFilter
