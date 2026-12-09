namespace ParserProofs.ComposeCallbackCarriers

private def functionPrefix := "Lkotlin/jvm/functions/Function"

private def loweredCarrier (logical : String) : Option String := do
  let suffix ← logical.dropPrefix? functionPrefix
  let digits ← suffix.dropSuffix? ";".toSubstring
  if digits.bsize > 2 then failure
  let arity ← digits.toNat?
  if arity + 2 > 22 || digits.toString != toString arity then failure
  return functionPrefix ++ toString (arity + 2) ++ ";"

def matchesParameter (physical logical : String) (callback : Bool) : Bool :=
  if callback then
    loweredCarrier logical == some physical
  else
    physical == if logical == "V" then "Lkotlin/Unit;" else logical

def matchesSignature (physical logical : Array String) (callbacks : Array Nat) (leading : Nat) : Bool :=
  physical.size == logical.size && !callbacks.isEmpty
    && callbacks.all (· < logical.size - leading)
    && (physical.zip logical).zipIdx.all fun ((actual, source), index) =>
      matchesParameter actual source (index >= leading && callbacks.contains (index - leading))

theorem unit_parameter_is_boxed (physical : String) :
    matchesParameter physical "V" false = (physical == "Lkotlin/Unit;") := rfl

theorem leading_parameter_matches_as_ordinary (physical logical : String)
    (callbacks : Array Nat) {index leading : Nat} (h : index < leading) :
    matchesParameter physical logical (index >= leading && callbacks.contains (index - leading))
      = matchesParameter physical logical false := by
  simp [Nat.not_le_of_lt h]

end ParserProofs.ComposeCallbackCarriers
