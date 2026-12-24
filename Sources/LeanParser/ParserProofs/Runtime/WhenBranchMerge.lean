import ParserProofs.WhenExpressionPlans

namespace ParserProofs.Runtime.WhenBranchMerge

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  output : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def isBit (word : UInt64) : Bool :=
  word == 0 || word == 1

private def bitsAreValid (words : Array UInt64) (start count : Nat) : Bool :=
  (List.range count).all fun offset => isBit (wordAt words (start + offset))

private def readBits (words : Array UInt64) (start count : Nat) : List Bool :=
  (List.range count).map fun offset => wordAt words (start + offset) == 1

private def wordOfBool (value : Bool) : UInt64 :=
  if value then 1 else 0

private def localEvidence
    (words : Array UInt64) (start branchCount localIndex : Nat) : List Bool :=
  readBits words (start + localIndex * branchCount) branchCount

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  if words.size < 3 then
    ⟨0, #[]⟩
  else
    let exhaustiveWord := wordAt words 0
    let statementWord := wordAt words 1
    let branchCount := (wordAt words 2).toNat
    let localCountIndex := 3 + branchCount
    let localCount := (wordAt words localCountIndex).toNat
    let evidenceStart := localCountIndex + 1
    let expectedSize := evidenceStart + branchCount * localCount
    let shapeValid := words.size == expectedSize
    if !shapeValid then
      ⟨0, #[]⟩
    else
      let bitsValid := isBit exhaustiveWord && isBit statementWord &&
        bitsAreValid words 3 branchCount &&
        bitsAreValid words evidenceStart (branchCount * localCount)
      if !bitsValid then
        ⟨0, #[]⟩
      else
        let isExhaustive := exhaustiveWord == 1
        let isStatementContext := statementWord == 1
        let branchCompletes := readBits words 3 branchCount
        let initMask := initializationBranchMask isExhaustive branchCompletes
        let initializedLocals := (List.range localCount).map fun localIndex =>
          localInitializedAtJoin isExhaustive branchCompletes
            (localEvidence words evidenceStart branchCount localIndex)
        let output :=
          [UInt64.ofNat branchCount] ++
            branchCompletes.map wordOfBool ++
            initMask.map wordOfBool ++
            [wordOfBool (includesIncomingState isExhaustive),
             wordOfBool (resultIsUnit isExhaustive isStatementContext),
             UInt64.ofNat localCount] ++
            initializedLocals.map wordOfBool
        ⟨1, output.toArray⟩

end ParserProofs.Runtime.WhenBranchMerge
