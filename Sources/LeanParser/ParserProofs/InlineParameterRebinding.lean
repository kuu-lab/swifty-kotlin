import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.InlineParameterRebinding

inductive Event where
  | label
  | copy (destination source : UInt64)
  | symbolRef (destination symbol : UInt64)
  | write (destination : UInt64)

abbrev ExprMap := Std.HashMap UInt64 UInt64

structure ScanState where
  provenance : ExprMap := {}
  rebound : Std.HashSet UInt64 := {}

def storageSymbols (events : Array Event) : ExprMap :=
  events.foldl (fun storage event =>
    match event with
    | .symbolRef destination symbol => storage.insert destination symbol
    | _ => storage) {}

def copySource (provenance : ExprMap) (current : UInt64) : Nat → UInt64
  | 0 => current
  | fuel + 1 =>
    match provenance[current]? with
    | some source => if source == current then current else copySource provenance source fuel
    | none => current

private def recordWrite (storage : ExprMap) (state : ScanState) (destination : UInt64) :
    ScanState :=
  match storage[destination]? with
  | some symbol => { state with rebound := state.rebound.insert symbol }
  | none => state

private def overwrite (storage : ExprMap) (state : ScanState) (destination : UInt64) :
    ScanState :=
  recordWrite storage { state with provenance := state.provenance.erase destination } destination

def step (storage : ExprMap) (state : ScanState) : Event → ScanState
  | .label => { state with provenance := {} }
  | .copy destination source =>
    let origin := copySource state.provenance source 16
    let updated := { state with provenance := state.provenance.insert destination origin }
    if origin == destination then updated else recordWrite storage updated destination
  | .symbolRef destination symbol =>
    if storage[destination]? == some symbol then state else overwrite storage state destination
  | .write destination => overwrite storage state destination

def scan (events : Array Event) : Std.HashSet UInt64 :=
  (events.foldl (step (storageSymbols events)) {}).rebound

theorem label_clears_provenance (storage : ExprMap) (state : ScanState) :
    (step storage state .label).provenance = {} := rfl

theorem label_preserves_rebound (storage : ExprMap) (state : ScanState) :
    (step storage state .label).rebound = state.rebound := rfl

theorem invariant_copy_preserves_rebound (storage : ExprMap) (state : ScanState)
    (destination source : UInt64) (same : copySource state.provenance source 16 = destination) :
    (step storage state (.copy destination source)).rebound = state.rebound := by
  simp [step, same]

example : (scan #[.symbolRef 0 20, .copy 1 0, .copy 0 1]).contains 20 = false := by
  native_decide

example : (scan #[.symbolRef 0 20, .copy 1 0, .label, .copy 0 1]).contains 20 = true := by
  native_decide

example : (scan #[.symbolRef 0 20, .copy 1 0, .write 1, .copy 0 1]).contains 20 = true := by
  native_decide

example : (scan #[.symbolRef 0 20, .symbolRef 0 21]).contains 21 = true := by
  native_decide

private def chain (length : Nat) : ExprMap := Id.run do
  let mut edges : ExprMap := {}
  for i in [:length] do
    edges := edges.insert (i + 1).toUInt64 i.toUInt64
  return edges

example : copySource (chain 17) 16 16 = 0 ∧ copySource (chain 17) 17 16 = 1 := by
  native_decide

end ParserProofs.InlineParameterRebinding
