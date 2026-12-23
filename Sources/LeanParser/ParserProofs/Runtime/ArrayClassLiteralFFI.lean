import ParserProofs.ReflectionTypePlanning

namespace ParserProofs.Runtime.ArrayClassLiteralFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index : UInt64) (word : UInt64) : IO Unit

structure Input where
  words : Array UInt64

structure Result where
  accepted : UInt64

private def classify (words : List UInt64) : Result :=
  ⟨if ParserProofs.ArrayClassLiteral.accepts words then 1 else 0⟩

-- @describe word ParserProofs.Runtime.ArrayClassLiteralFFI.run
def run (input : Input) : Result :=
  classify input.words.toList

@[export kswiftk_lean_array_class_literal_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut words : List UInt64 := []
  for i in [0:inputCount.toNat] do
    words := readWord context (UInt64.ofNat (inputCount.toNat - 1 - i)) :: words
  writeWord context 0 (classify words).accepted
  return 1

end ParserProofs.Runtime.ArrayClassLiteralFFI
