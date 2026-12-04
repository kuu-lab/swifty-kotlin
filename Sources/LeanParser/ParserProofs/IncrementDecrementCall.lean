set_option warningAsError true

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
