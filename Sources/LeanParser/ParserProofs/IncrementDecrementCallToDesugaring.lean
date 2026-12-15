set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.IncrementDecrementCall

inductive ArgumentGroup where
  | captures | dispatchReceiver | target | context | normalized | reified | defaultMasks
  deriving DecidableEq

inductive Dispatch where
  | runtimeCollection | virtual | direct
  deriving DecidableEq

structure Plan where
  usesDefaultStub : Bool
  virtualUsesDispatchReceiver : Bool
  arguments : List ArgumentGroup
  ordinaryDispatches : List Dispatch

def plan (hasDispatchReceiver hasOmittedDefaults hasExternalCallee hasExternalStub : Bool) : Plan :=
  let usesDefaultStub := hasOmittedDefaults && (!hasExternalCallee || hasExternalStub)
  { usesDefaultStub
    virtualUsesDispatchReceiver := hasDispatchReceiver
    arguments := [.captures] ++ (if hasDispatchReceiver then [.dispatchReceiver] else []) ++
      [.target, .context, .normalized, .reified] ++ (if usesDefaultStub then [.defaultMasks] else [])
    ordinaryDispatches := if usesDefaultStub then [] else [.runtimeCollection, .virtual, .direct] }

theorem target_once (receiver omitted external stub : Bool) :
    ((plan receiver omitted external stub).arguments.filter (· == .target)) = [.target] := by
  cases receiver <;> cases omitted <;> cases external <;> cases stub <;> decide

theorem receiver_precedes_target (omitted external stub : Bool) :
    (plan true omitted external stub).arguments.take 4 =
      [.captures, .dispatchReceiver, .target, .context] := by
  cases omitted <;> cases external <;> cases stub <;> decide

theorem default_stub_excludes_ordinary_dispatch (receiver omitted external stub : Bool) :
    ((plan receiver omitted external stub).usesDefaultStub = true) ↔
      ((plan receiver omitted external stub).ordinaryDispatches = [] ∧
        (plan receiver omitted external stub).arguments.getLast? = some .defaultMasks) := by
  cases receiver <;> cases omitted <;> cases external <;> cases stub <;> decide

theorem external_callee_without_stub (receiver omitted : Bool) :
    (plan receiver omitted true false).ordinaryDispatches = [.runtimeCollection, .virtual, .direct] := by
  cases omitted <;> rfl

end ParserProofs.IncrementDecrementCall
end

section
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
end
