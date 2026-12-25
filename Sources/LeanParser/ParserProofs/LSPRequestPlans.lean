import Init.Data.List.Sort.Lemmas

/-! Language server request filtering and document symbol planning. -/

section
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
end

section
namespace ParserProofs.DocumentSymbolPlan

inductive Shape where
  | classDecl | enumClass | interfaceDecl | objectDecl | functionDecl
  | immutableProperty | mutableProperty | typeAlias | enumEntry
  deriving DecidableEq

inductive Role where
  | topLevel | enumEntry | memberProperty | memberFunction | nestedClass | nestedObject | companion
  deriving DecidableEq

def Role.isMember : Role → Bool
  | .memberProperty | .memberFunction => true
  | _ => false

def Role.tieRank : Role → Nat
  | .topLevel | .enumEntry => 0
  | .memberProperty => 1
  | .memberFunction => 2
  | .nestedClass => 3
  | .nestedObject => 4
  | .companion => 5

-- The result is the LSP SymbolKind wire value.
def symbolKind (shape : Shape) (role : Role) : UInt64 :=
  match shape with
  | .classDecl | .typeAlias => 5
  | .enumClass => 10
  | .interfaceDecl => 11
  | .objectDecl => 19
  | .functionDecl => if role.isMember then 6 else 12
  | .immutableProperty => if role.isMember then 7 else 14
  | .mutableProperty => if role.isMember then 7 else 13
  | .enumEntry => 22

structure Candidate where
  index : UInt64
  line : UInt64
  character : UInt64
  shape : Shape
  role : Role

def Candidate.precedes (lhs rhs : Candidate) : Bool :=
  if lhs.line != rhs.line then lhs.line < rhs.line
  else if lhs.character != rhs.character then lhs.character < rhs.character
  else lhs.role.tieRank ≤ rhs.role.tieRank

def order (children : Bool) (candidates : List Candidate) : List Candidate :=
  if children then
    candidates.mergeSort Candidate.precedes
  else
    candidates

theorem topLevelOrder (candidates : List Candidate) : order false candidates = candidates := rfl

theorem childOrderPermutes (candidates : List Candidate) : (order true candidates).Perm candidates :=
  List.mergeSort_perm _ _

theorem memberPropertiesShareKind (role : Role) (member : role.isMember = true) :
    symbolKind .immutableProperty role = symbolKind .mutableProperty role := by
  simp [symbolKind, member]

end ParserProofs.DocumentSymbolPlan
end
