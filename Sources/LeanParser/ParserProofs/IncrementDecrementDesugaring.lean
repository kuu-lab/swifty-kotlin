set_option warningAsError true

namespace ParserProofs.IncrementDecrementDesugaring

inductive Target where
  | name | member | indexed
  deriving DecidableEq

inductive EvaluationOrder where
  | saveThenAssign | assignThenSave | assignThenRead
  deriving DecidableEq

inductive Component where
  | name | thisReference | integerLiteral | expression
  deriving DecidableEq

def captureIndexedComponent : Component → Bool
  | .name | .expression => true
  | .thisReference | .integerLiteral => false

structure Plan where
  order : EvaluationOrder
  captures : List Bool

def plan (target : Target) (isPrefix : Bool) (components : List Component) : Plan :=
  let captures := match target with
    | .name => []
    | .member => [true]
    | .indexed => components.map captureIndexedComponent
  let order := match isPrefix, target with
    | false, _ => .saveThenAssign
    | true, .indexed => .assignThenRead
    | true, _ => .assignThenSave
  ⟨order, captures⟩

theorem postfixSavesBeforeAssigning (target : Target) (components : List Component) :
    (plan target false components).order = .saveThenAssign := rfl

theorem prefixNameAndMemberSaveAfterAssignment (components : List Component) :
    (plan .name true components).order = .assignThenSave ∧
    (plan .member true components).order = .assignThenSave := ⟨rfl, rfl⟩

theorem prefixIndexedReadsAfterAssignment (components : List Component) :
    (plan .indexed true components).order = .assignThenRead := rfl

theorem memberAlwaysCapturesReceiver (isPrefix : Bool) (components : List Component) :
    (plan .member isPrefix components).captures = [true] := rfl

theorem indexedCaptureCount (isPrefix : Bool) (components : List Component) :
    (plan .indexed isPrefix components).captures.length = components.length := by
  change (components.map captureIndexedComponent).length = components.length
  simp

theorem indexedCapturesAtOriginalPosition (isPrefix : Bool) (components : List Component) (i : Nat) :
    (plan .indexed isPrefix components).captures[i]? = components[i]?.map captureIndexedComponent := by
  change (components.map captureIndexedComponent)[i]? = components[i]?.map captureIndexedComponent
  simp

theorem indexedCapturesNameReferences (isPrefix : Bool) (rest : List Component) :
    (plan .indexed isPrefix (.name :: rest)).captures = true :: rest.map captureIndexedComponent :=
  rfl

end ParserProofs.IncrementDecrementDesugaring
