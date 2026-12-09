/-
Record-shaped wasm local slot planning for the generated scan binding. The
input layout is identical to the original word stream; the output trailing
array reproduces the original `[assignmentCount, pairs..., scratch, next]`
encoding exactly. Malformed input reports valid = 0.
-/
import ParserProofs.WasmLocalSlots

namespace ParserProofs.Runtime.WasmLocalSlots

open ParserProofs.WasmLocalSlots

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def readNatV (vals : Array UInt64) (total index : Nat) : Option Nat :=
  if index >= total then none else some (vals.getD index 0).toNat

private def readPairsV (vals : Array UInt64) (total index count : Nat) : Option (List (Nat × Nat) × Nat) :=
  if index > total || count * 2 > total - index then none
  else
    let pairs := (List.range count).map fun offset =>
      ((vals.getD (index + offset * 2) 0).toNat, (vals.getD (index + offset * 2 + 1) 0).toNat)
    some (pairs, index + count * 2)

private def readNatsV (vals : Array UInt64) (total index count : Nat) : Option (List Nat × Nat) :=
  if index > total || count > total - index then none
  else
    let ns := (List.range count).map fun offset => (vals.getD (index + offset) 0).toNat
    some (ns, index + count)

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let total := vals.size
  match readNatV vals total 0, readNatV vals total 1, readNatV vals total 2, readNatV vals total 3 with
  | some paramCount, some bodyCount, some reuseWord, some defCount =>
    if reuseWord > 1 then ⟨0, #[]⟩ else
    match readPairsV vals total 4 defCount with
    | none => ⟨0, #[]⟩
    | some (defs, useCountIndex) =>
      match readNatV vals total useCountIndex with
      | none => ⟨0, #[]⟩
      | some useCount =>
        match readPairsV vals total (useCountIndex + 1) useCount with
        | none => ⟨0, #[]⟩
        | some (uses, boundaryCountIndex) =>
          match readNatV vals total boundaryCountIndex with
          | none => ⟨0, #[]⟩
          | some boundaryCount =>
            match readNatsV vals total (boundaryCountIndex + 1) boundaryCount with
            | none => ⟨0, #[]⟩
            | some (boundaries, loopCountIndex) =>
              match readNatV vals total loopCountIndex with
              | none => ⟨0, #[]⟩
              | some loopCount =>
                match readPairsV vals total (loopCountIndex + 1) loopCount with
                | none => ⟨0, #[]⟩
                | some (loops, finalIndex) =>
                  if finalIndex != total then ⟨0, #[]⟩ else
                  let result := wlPlan {
                    paramCount := paramCount
                    bodyCount := bodyCount
                    reuse := reuseWord == 1
                    defs := defs
                    uses := uses
                    boundaries := boundaries
                    loops := loops
                  }
                  let assignmentWords := result.assignments.flatMap fun pair =>
                    [UInt64.ofNat pair.1, UInt64.ofNat pair.2]
                  ⟨1, (([UInt64.ofNat result.assignments.length] ++ assignmentWords ++
                    [UInt64.ofNat result.scratchLocal, UInt64.ofNat result.nextLocal])).toArray⟩
  | _, _, _, _ => ⟨0, #[]⟩

end ParserProofs.Runtime.WasmLocalSlots
