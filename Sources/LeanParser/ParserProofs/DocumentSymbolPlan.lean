import Init.Data.List.Sort.Lemmas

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
