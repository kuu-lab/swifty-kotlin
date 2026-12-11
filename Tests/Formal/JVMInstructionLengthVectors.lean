import ParserProofs.Runtime.JVMInstructionLengthScan

open ParserProofs.Runtime.JVMInstructionLengthScan

def bigEndian (word : Nat) : Array UInt64 :=
  #[word / 16777216, word / 65536 % 256, word / 256 % 256, word % 256].map Nat.toUInt64

def switchCode (pc op countA countB payload : Nat) : Array UInt64 :=
  let padding := 3 - pc % 4
  let leading := Array.replicate pc 0 ++ #[op.toUInt64] ++ Array.replicate padding 0 ++ #[0, 0, 0, 0]
  let bounds := if op == 0xaa then bigEndian countA ++ bigEndian countB else bigEndian countA
  leading ++ bounds ++ Array.replicate payload 0

def scanLength (code : Array UInt64) (pc : Nat) : UInt64 :=
  (run ⟨code, pc.toUInt64, code.size.toUInt64⟩).length

def fixedVectors : List (Nat × Nat × Nat) :=
  (List.range 12).flatMap fun pc =>
    ((List.range 256).filter fun opcode => ![0xaa, 0xab, 0xc4].contains opcode).flatMap fun opcode =>
      (List.range 8).map fun operands => (pc, opcode, operands + 1)

def fixedVectorMatches : Nat × Nat × Nat → Bool
  | (pc, opcode, available) =>
    let width := (ParserProofs.JVMReifiedBody.fixedOpcodeWidth opcode).getD 0
    let code := Array.replicate pc 0 ++ #[opcode.toUInt64] ++ Array.replicate (available - 1) 0
    (scanLength code pc).toNat == if width ≤ available then width else 0

def check (description : String) (code : Array UInt64) (pc expected : Nat) : IO Unit := do
  let actual := scanLength code pc
  if actual.toNat != expected then
    throw (IO.userError s!"{description}: pc {pc}, size {code.size}, expected {expected}, got {actual}")

def main : IO Unit := do
  for vector in fixedVectors do
    unless fixedVectorMatches vector do
      let (pc, opcode, available) := vector
      throw (IO.userError s!"fixed opcode {opcode}: pc {pc}, available bytes {available}")
  let mut count := fixedVectors.length
  for pc in [0:12] do
    for (operand, width) in [(0x15, 4), (0x84, 6)] do
      let code : Array UInt64 := Array.replicate pc 0 ++ #[0xc4, operand.toUInt64] ++ Array.replicate (width - 2) 0
      for remaining in [0:width + 1] do
        check s!"wide {operand}" (code.extract 0 (pc + remaining)) pc (if remaining == width then width else 0)
        count := count + 1
    for (opcode, a, b, payload) in [
        (0xaa, 0xfffffffe, 1, 16), (0xaa, 0x80000000, 0x80000000, 4),
        (0xab, 0, 0, 0), (0xab, 40, 0, 320)] do
      let code := switchCode pc opcode a b payload
      for size in [pc:code.size + 1] do
        check s!"valid switch {opcode} with possible truncation"
          (code.extract 0 size) pc (if size == code.size then code.size - pc else 0)
        count := count + 1
    for (opcode, a, b) in [
        (0xaa, 1, 0), (0xaa, 0, 0xffffffff), (0xaa, 0x80000000, 0x7fffffff),
        (0xab, 0x80000000, 0), (0xab, 0xffffffff, 0), (0xab, 0x7fffffff, 0)] do
      check s!"invalid or oversized switch {opcode}" (switchCode pc opcode a b 8) pc 0
      count := count + 1
  IO.println s!"Passed {count} instruction length vectors"
