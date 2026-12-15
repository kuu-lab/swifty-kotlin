import Std.Data.HashMap
import Std.Data.HashSet

namespace ParserProofs.SuspendObjectEntries

inductive Event where
  | literal (expr value : UInt64)
  | copy (source target : UInt64)
  | interface (typeExpr slot : UInt64)
  | method (slot instruction : UInt64)

private inductive Fact where
  | unknown
  | literal (value : UInt64)
  | ambiguous
  deriving DecidableEq, Inhabited

private def Fact.join (left right : Fact) : Fact :=
  match left, right with
  | .unknown, fact | fact, .unknown => fact
  | .literal a, .literal b => if a = b then .literal a else .ambiguous
  | _, _ => .ambiguous

private def Fact.rank : Fact → Nat
  | .unknown => 0
  | .literal _ => 1
  | .ambiguous => 2

private theorem Fact.join_ambiguous (right : Fact) :
    Fact.join .ambiguous right = .ambiguous := by
  cases right <;> rfl

private theorem Fact.join_raises_rank (left right : Fact) (h : left.join right ≠ left) :
    left.rank < (left.join right).rank := by
  cases left <;> cases right <;> simp [Fact.join, Fact.rank] at h ⊢
  rename_i a b
  split <;> simp_all

private def collectFacts (events : Array Event) : Std.HashMap UInt64 Fact := Id.run do
  let mut facts : Std.HashMap UInt64 Fact := {}
  let mut successors : Std.HashMap UInt64 (List UInt64) := {}
  let mut pending : List UInt64 := []
  for event in events do
    match event with
    | .literal expr value =>
      let previous := facts.getD expr .unknown
      let next := previous.join (.literal value)
      if next ≠ previous then
        facts := facts.insert expr next
        pending := expr :: pending
    | .copy source target =>
      successors := successors.insert source (target :: successors.getD source [])
    | _ => pure ()
  repeat
    let expr :: rest := pending | break
    pending := rest
    let fact := facts.getD expr .unknown
    for target in successors.getD expr [] do
      let previous := facts.getD target .unknown
      let next := previous.join fact
      if next ≠ previous then
        facts := facts.insert target next
        pending := target :: pending
  return facts

def plan (suspendTypes : Std.HashSet UInt64) (events : Array Event) : Array UInt64 := Id.run do
  let facts := collectFacts events
  let mut suspendSlots : Std.HashSet UInt64 := {}
  let mut registrations := #[]
  for event in events do
    match event with
    | .interface typeExpr slot =>
      if let .literal value := facts.getD typeExpr .unknown then
        if suspendTypes.contains value then
          suspendSlots := suspendSlots.insert slot
    | .method slot instruction =>
      if suspendSlots.contains slot then
        registrations := registrations.push instruction
    | _ => pure ()
  return registrations

end ParserProofs.SuspendObjectEntries
