set_option warningAsError true

namespace ParserProofs.WasmTableSlots

/-- First zero-based occurrence of a function in the element table. -/
def wtSlotOf? (function : Nat) : List Nat → Option Nat
  | [] => none
  | head :: tail =>
    if head == function then some 0 else (wtSlotOf? function tail).map (· + 1)

/-- Register one function reference. Existing entries keep their slot; fresh
    functions receive the first unused slot, which is the current table length. -/
def wtRegister (table : List Nat) (function : Nat) : Nat × List Nat :=
  match wtSlotOf? function table with
  | some slot => (slot, table)
  | none => (table.length, table ++ [function])

/-- Plan a module table from the ordered stream of function references. -/
def wtPlan (references : List Nat) : List Nat :=
  (references.foldl (fun state function =>
    let (table, _) := state
    let (_, next) := wtRegister table function
    (next, ())) ([], ())).1

theorem wtRegister_reuses_existing_slot
    (table : List Nat) (function slot : Nat)
    (h : wtSlotOf? function table = some slot) :
    wtRegister table function = (slot, table) := by
  simp [wtRegister, h]

theorem wtRegister_appends_at_first_free_slot
    (table : List Nat) (function : Nat)
    (h : wtSlotOf? function table = none) :
    wtRegister table function = (table.length, table ++ [function]) := by
  simp [wtRegister, h]

theorem wtDuplicate_references_keep_first_slot_and_table :
    wtPlan [4, 2, 4, 9, 2] = [4, 2, 9] := by
  native_decide

theorem wtElement_lookup_round_trips_registered_functions :
    let table := wtPlan [4, 2, 4, 9, 2]
    (table[0]?, table[1]?, table[2]?, table.length) = (some 4, some 2, some 9, 3) := by
  native_decide

theorem wtEmpty_table_stays_empty :
    wtPlan [] = [] := by
  native_decide

end ParserProofs.WasmTableSlots
