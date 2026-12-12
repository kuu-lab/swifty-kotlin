set_option warningAsError true

namespace ParserProofs.CollectionMemberRewrite

structure Input where
  operation : Nat
  argumentCount : Nat
  list : Bool
  map : Bool
  set : Bool
  array : Bool
  range : Bool
  ulongRange : Bool
  deriving DecidableEq

structure Plan where
  target : Nat
  preserveThrownResult : Bool
  deriving DecidableEq

def sourceFallback : Nat := 0
def listSize : Nat := 1
def mapSize : Nat := 2
def setSize : Nat := 3
def arraySize : Nat := 4
def rangeCount : Nat := 5
def listIsEmpty : Nat := 6
def setIsEmpty : Nat := 7
def mapIsEmpty : Nat := 8
def rangeIsEmpty : Nat := 9
def sizeOperation : Nat := 0
def countOperation : Nat := 1
def isEmptyOperation : Nat := 2

def selectSize (input : Input) : Nat :=
  if input.list then listSize
  else if input.map then mapSize
  else if input.set then setSize
  else if input.array then arraySize
  else if input.range && !input.ulongRange then rangeCount
  else sourceFallback

def selectIsEmpty (input : Input) : Nat :=
  if input.list then listIsEmpty
  else if input.set then setIsEmpty
  else if input.map then mapIsEmpty
  else if input.range && !input.ulongRange then rangeIsEmpty
  else sourceFallback

def select (input : Input) : Nat :=
  if input.argumentCount != 1 then sourceFallback
  else if input.operation == sizeOperation || input.operation == countOperation then selectSize input
  else if input.operation == isEmptyOperation then selectIsEmpty input
  else sourceFallback

def run (input : Input) : Plan :=
  let target := select input
  { target := target, preserveThrownResult := target == listSize || target == listIsEmpty }

theorem size_prefers_list_over_all_other_tracked_facts :
    run { operation := 0, argumentCount := 1, list := true, map := true, set := true,
          array := true, range := true, ulongRange := true } =
      { target := listSize, preserveThrownResult := true } := by
  rfl

theorem size_prefers_map_over_set_array_and_range :
    run { operation := 1, argumentCount := 1, list := false, map := true, set := true,
          array := true, range := true, ulongRange := false } =
      { target := mapSize, preserveThrownResult := false } := by
  rfl

theorem size_prefers_set_over_array_and_range :
    run { operation := 0, argumentCount := 1, list := false, map := false, set := true,
          array := true, range := true, ulongRange := false } =
      { target := setSize, preserveThrownResult := false } := by
  rfl

theorem size_prefers_array_over_range :
    run { operation := 0, argumentCount := 1, list := false, map := false, set := false,
          array := true, range := true, ulongRange := false } =
      { target := arraySize, preserveThrownResult := false } := by
  rfl

theorem unsigned_range_size_uses_source_fallback :
    run { operation := 1, argumentCount := 1, list := false, map := false, set := false,
          array := false, range := true, ulongRange := true } =
      { target := sourceFallback, preserveThrownResult := false } := by
  rfl

theorem is_empty_prefers_list_over_all_other_tracked_facts :
    run { operation := 2, argumentCount := 1, list := true, map := true, set := true,
          array := true, range := true, ulongRange := true } =
      { target := listIsEmpty, preserveThrownResult := true } := by
  rfl

theorem is_empty_prefers_set_over_map_and_range :
    run { operation := 2, argumentCount := 1, list := false, map := true, set := true,
          array := false, range := true, ulongRange := false } =
      { target := setIsEmpty, preserveThrownResult := false } := by
  rfl

theorem is_empty_prefers_map_over_range :
    run { operation := 2, argumentCount := 1, list := false, map := true, set := false,
          array := false, range := true, ulongRange := false } =
      { target := mapIsEmpty, preserveThrownResult := false } := by
  rfl

theorem unsigned_range_is_empty_uses_source_fallback :
    run { operation := 2, argumentCount := 1, list := false, map := false, set := false,
          array := false, range := true, ulongRange := true } =
      { target := sourceFallback, preserveThrownResult := false } := by
  rfl

theorem wrong_arity_uses_source_fallback :
    run { operation := 2, argumentCount := 2, list := true, map := false, set := false,
          array := false, range := false, ulongRange := false } =
      { target := sourceFallback, preserveThrownResult := false } := by
  rfl

end ParserProofs.CollectionMemberRewrite
