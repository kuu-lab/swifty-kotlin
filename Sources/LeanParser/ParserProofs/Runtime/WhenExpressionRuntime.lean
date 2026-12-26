import ParserProofs.WhenExpressionPlans

set_option warningAsError true

section

/- Original module: WhenBranchMerge. -/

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

-- @describe word ParserProofs.Runtime.WhenBranchMerge.run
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

end

section

/- Original module: WhenConditionDeduplication. -/

namespace ParserProofs.Runtime.WhenConditionDeduplication

open ParserProofs.WhenConditionDeduplication

structure ScanInput where
  words : Array UInt64
  deduplicate : Bool
  equalityKind : UInt64

structure ScanResult where
  words : Array UInt64

private def flag (flags mask : UInt64) : Bool :=
  flags &&& mask != 0

private def symbolFacts (id flags : UInt64) : SymbolFacts :=
  let kind := match flags &&& 7 with
    | 1 => SymbolKind.qualifier
    | 2 => SymbolKind.local
    | 3 => SymbolKind.property
    | 4 => SymbolKind.field
    | _ => SymbolKind.other
  { kind, id
    isConst := flag flags 0x0008
    isEnumEntry := flag flags 0x0010
    isMutable := flag flags 0x0020
    isLateinit := flag flags 0x0040
    isOpen := flag flags 0x0080
    isAbstract := flag flags 0x0100
    isImported := flag flags 0x0200
    isOverride := flag flags 0x0400
    isFinal := flag flags 0x0800
    hasCustomGetter := flag flags 0x1000
    hasDelegate := flag flags 0x2000
    hasExtensionReceiver := flag flags 0x4000 }

private def decodeFact (tag value flags : UInt64) : Fact :=
  if 1 ≤ tag && tag ≤ 10 then .literal tag value
  else match tag with
    | 11 => .name (symbolFacts value flags)
    | 12 => .member (symbolFacts value flags) (flag flags 0x8000)
    | 13 => .typeTest (if flag flags 1 then some value else none) (flag flags 2) (flag flags 4)
    | _ => .unknown

private def decodeKeys (words : List UInt64) (pureEquality : Bool) : List (Option Key) :=
  go words [] []
where
  go (words : List UInt64) (facts : List Fact) (keys : List (Option Key)) : List (Option Key) :=
    match words with
    | 0 :: rest =>
      let k := match facts with
        | .typeTest .. :: _ => key facts.reverse
        | _ => if pureEquality then key facts.reverse else none
      go rest [] (k :: keys)
    | tag :: value :: flags :: rest => go rest (decodeFact tag value flags :: facts) keys
    | _ => keys.reverse

private def repeatableEquality (kind : UInt64) : Bool :=
  match kind with
  | 0 | 1 | 2 | 3 => true
  | _ => false

-- @describe word ParserProofs.Runtime.WhenConditionDeduplication.run
def run (input : ScanInput) : ScanResult :=
  let pureEquality := !input.deduplicate || repeatableEquality input.equalityKind
  let keys := decodeKeys input.words.toList pureEquality
  let result := if input.deduplicate then (keepMask keys).map fun keep => if keep then 1 else 0
    else (keys.head?.join).getD []
  ⟨result.toArray⟩

end ParserProofs.Runtime.WhenConditionDeduplication

end

section

/- Original module: WhenSiblingRetryAttemptsToPlan. -/

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryAttempts

structure Input where
  wasError : Bool
  conforms : Bool
  hasErrors : Bool

structure Result where
  candidates : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryAttempts.run
def run (input : Input) : Result :=
  ⟨attempts input.wasError input.conforms input.hasErrors⟩

end ParserProofs.Runtime.WhenSiblingRetryAttempts
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryExpectation

structure Input where
  siblingCount : UInt64
  includesCurrent : Bool

structure Result where
  source : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryExpectation.run
def run (input : Input) : Result :=
  ⟨expectation input.siblingCount.toNat input.includesCurrent⟩

end ParserProofs.Runtime.WhenSiblingRetryExpectation
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryFinish

structure Input where
  adopted : Bool
  hasErrors : Bool
  isNothing : Bool

structure Result where
  restoreErrors : Bool
  addSibling : Bool

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryFinish.run
def run (input : Input) : Result :=
  ⟨restore input.adopted input.hasErrors,
   isSibling (!input.adopted) input.isNothing⟩

end ParserProofs.Runtime.WhenSiblingRetryFinish
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryGate

structure Input where
  hasExpectedType : Bool

structure Result where
  willPlan : Bool

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryGate.run
def run (input : Input) : Result :=
  ⟨enabled input.hasExpectedType⟩

end ParserProofs.Runtime.WhenSiblingRetryGate
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryPlan

structure Input where
  branches : Array UInt64
  errorType : UInt64
  nothingType : UInt64

structure Result where
  siblingCount : UInt64
  positions : Array UInt64

-- @describe word ParserProofs.Runtime.WhenSiblingRetryPlan.run
def run (input : Input) : Result := Id.run do
  let mut siblings := #[]
  let mut retries := #[]
  for index in [:input.branches.size] do
    let branch := input.branches[index]!
    let type := branch >>> 1
    if isSibling (type == input.errorType) (type == input.nothingType) then
      siblings := siblings.push index.toUInt64
    if branch &&& 1 == 1 then
      retries := retries.push index.toUInt64
  return ⟨siblings.size.toUInt64, siblings ++ retries⟩

end ParserProofs.Runtime.WhenSiblingRetryPlan
end

end
