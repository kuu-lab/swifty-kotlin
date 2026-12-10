import ParserProofs.JVMStringFormat

namespace ParserProofs.Runtime.JVMStringFormat

structure ScanInput where
  spreadFlags : Array UInt64
  symbolName : UInt64
  formatName : UInt64
  parentSegmentCount : UInt64
  parentFirst : UInt64
  parentSecond : UInt64
  parentThird : UInt64
  kotlinName : UInt64
  stringName : UInt64
  companionName : UInt64
  argumentCount : UInt64
  hasReceiver : UInt64

structure ScanResult where
  words : Array UInt64

private def binaryWord (word : UInt64) : Bool :=
  word == 0 || word == 1

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let flagWords := input.spreadFlags.toList
  let validTransport :=
    flagWords.all binaryWord &&
      binaryWord input.hasReceiver &&
      flagWords.length == input.argumentCount.toNat - 1
  if !validTransport then
    ⟨#[UInt64.ofNat ParserProofs.JVMStringFormat.statusMalformed]⟩
  else
    let shape : ParserProofs.JVMStringFormat.CallShape := {
      symbolName := input.symbolName.toNat
      formatName := input.formatName.toNat
      parentSegmentCount := input.parentSegmentCount.toNat
      parentFirst := input.parentFirst.toNat
      parentSecond := input.parentSecond.toNat
      parentThird := input.parentThird.toNat
      kotlinName := input.kotlinName.toNat
      stringName := input.stringName.toNat
      companionName := input.companionName.toNat
      argumentCount := input.argumentCount.toNat
    }
    let flags := flagWords.map fun word => word == 1
    let applicable := ParserProofs.JVMStringFormat.applies shape
    let steps := ParserProofs.JVMStringFormat.evaluationSteps (input.hasReceiver == 1) flags
    let encoded := ParserProofs.JVMStringFormat.encodeDecision applicable steps
    ⟨(encoded.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.JVMStringFormat
