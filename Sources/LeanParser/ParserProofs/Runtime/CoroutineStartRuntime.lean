namespace ParserProofs.Runtime.CoroutineStartRuntime

inductive CalleePair where
  | launchDefault
  | launchLazy
  | launchUndispatched
  | asyncDefault
  | asyncLazy
  | asyncUndispatched
  | asyncAtomic
  deriving DecidableEq

def select (isAsync : Bool) (entry : String) : CalleePair :=
  if entry = "LAZY" then
    if isAsync then .asyncLazy else .launchLazy
  else if entry = "UNDISPATCHED" then
    if isAsync then .asyncUndispatched else .launchUndispatched
  else if entry = "ATOMIC" ∧ isAsync = true then
    .asyncAtomic
  else
    if isAsync then .asyncDefault else .launchDefault

private def CalleePair.tag : CalleePair → UInt8
  | .launchDefault => 0
  | .launchLazy => 1
  | .launchUndispatched => 2
  | .asyncDefault => 3
  | .asyncLazy => 4
  | .asyncUndispatched => 5
  | .asyncAtomic => 6

structure Input where
  entry : ByteArray
  isAsync : Bool

structure Result where
  pairTag : UInt8

-- @describe word
def run (input : Input) : Result :=
  ⟨(select input.isAsync ((String.fromUTF8? input.entry).getD "")).tag⟩

theorem unknownUsesDefault (isAsync : Bool) (entry : String)
    (notLazy : entry ≠ "LAZY") (notUndispatched : entry ≠ "UNDISPATCHED")
    (notAtomic : entry ≠ "ATOMIC") :
    select isAsync entry = select isAsync "DEFAULT" := by
  simp [select, notLazy, notUndispatched, notAtomic]

theorem launchAtomicUsesDefault :
    select false "ATOMIC" = select false "DEFAULT" := by decide

theorem asyncAtomicUsesDedicatedPair :
    select true "ATOMIC" = .asyncAtomic := by decide

theorem lazyAndUndispatchedUseDedicatedPairs :
    select false "LAZY" = .launchLazy ∧ select true "LAZY" = .asyncLazy ∧
    select false "UNDISPATCHED" = .launchUndispatched ∧
    select true "UNDISPATCHED" = .asyncUndispatched := by decide

end ParserProofs.Runtime.CoroutineStartRuntime
