set_option warningAsError true

namespace ParserProofs.JVMConstantPoolSeeding

abbrev PoolEntry := List UInt8

def dynamicConstantTag : UInt8 := 17
def invokeDynamicTag : UInt8 := 18
def placeholderEntry : PoolEntry := [3, 0, 0, 0, 0]
def maximumPoolCount : Nat := 65535

def isDynamicEntry : PoolEntry → Bool
  | tag :: _ => tag == dynamicConstantTag || tag == invokeDynamicTag
  | [] => false

def seedEntry (entry : PoolEntry) : PoolEntry :=
  if isDynamicEntry entry then placeholderEntry else entry

def seedEntries (entries : List PoolEntry) : List PoolEntry :=
  entries.map seedEntry

def markFirstLoop (seen : List PoolEntry) : List PoolEntry → List Bool → List Bool
  | [], acc => acc.reverse
  | entry :: rest, acc =>
    if entry == [] || seen.contains entry then
      markFirstLoop seen rest (false :: acc)
    else
      markFirstLoop (entry :: seen) rest (true :: acc)

def firstOccurrenceFlags (entries : List PoolEntry) : List Bool :=
  markFirstLoop [] entries []

def seedPlan (entries : List PoolEntry) : Option (List PoolEntry × List Bool) :=
  if entries.length + 1 <= maximumPoolCount then
    let seeded := seedEntries entries
    some (seeded, firstOccurrenceFlags seeded)
  else
    none

theorem placeholder_has_integer_entry_size :
    placeholderEntry.length = 5 := rfl

theorem dynamic_entries_use_equal_size_placeholder :
    seedEntry [17, 1, 2, 3, 4] = placeholderEntry ∧
    seedEntry [18, 1, 2, 3, 4] = placeholderEntry := by native_decide

theorem ordinary_wide_and_reserved_entries_are_copied :
    seedEntries [[5, 0, 0, 0, 0, 0, 0, 0, 1], [], [1, 0, 1, 120]] =
      [[5, 0, 0, 0, 0, 0, 0, 0, 1], [], [1, 0, 1, 120]] := by native_decide

theorem duplicate_and_empty_entries_are_not_indexed :
    firstOccurrenceFlags [[3, 0, 0, 0, 1], [], [3, 0, 0, 0, 1], [1, 0, 1, 120]] =
      [true, false, false, true] := by native_decide

theorem dynamic_duplicates_share_first_placeholder_index :
    seedPlan [[17, 0, 0, 0, 1], [18, 0, 0, 0, 2]] =
      some ([placeholderEntry, placeholderEntry], [true, false]) := by native_decide

theorem pool_count_limit_instance :
    seedPlan (List.replicate 65535 [3, 0, 0, 0, 0]) = none ∧
    (seedPlan (List.replicate 65534 [3, 0, 0, 0, 0])).isSome := by native_decide

end ParserProofs.JVMConstantPoolSeeding
