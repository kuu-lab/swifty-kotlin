namespace ParserProofs.Runtime.WordReader

abbrev Reader := ReaderT (Array UInt64) (StateT Nat Option)

@[inline] def word : Reader UInt64 := do
  let words ← read
  let index ← get
  let value ← words[index]?
  set (index + 1)
  return value

@[inline] def nat : Reader Nat := return (← word).toNat

@[inline] def index (bound : Nat) : Reader Nat := do
  let value ← nat
  if value < bound then return value
  failure

/-- Repeatedly read a value consuming at least one word. Reject counts larger
than the remaining frame before traversing it. -/
@[specialize] def times (count : Nat) (element : Reader α) : Reader (List α) := do
  guard (count ≤ (← read).size - (← get))
  let mut values := []
  for _ in [:count] do
    values := (← element) :: values
  return values.reverse

@[specialize] def counted (element : Reader α) : Reader (List α) := do
  times (← nat) element

/-- Decode a complete frame; trailing words are not accepted. -/
@[specialize] def decodeAll (reader : Reader α) (words : Array UInt64) : Option α := do
  let (result, consumed) ← (reader.run words).run 0
  guard (consumed == words.size)
  return result

end ParserProofs.Runtime.WordReader
