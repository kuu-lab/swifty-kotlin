set_option warningAsError true

namespace ParserProofs.Runtime.WordPlan

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index value : UInt64) : IO Unit

@[inline] def run (plan : (Nat → UInt64) → Nat → Except String (Array UInt64))
    (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let words ← match plan (fun i => readWord context i.toUInt64) inputCount.toNat with
    | .error message => throw (IO.userError message)
    | .ok words => pure words
  for h : i in [:words.size] do
    writeWord context i.toUInt64 words[i]
  return words.size.toUInt64

end ParserProofs.Runtime.WordPlan
