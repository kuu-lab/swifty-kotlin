import ParserProofs.JVMReifiedBody

namespace ParserProofs.Runtime.JVMReifiedBodyScan

open ParserProofs.JVMReifiedBody

structure Input where
  words : Array UInt64
  codeSize : UInt64

structure Result where
  status : UInt8
  sites : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let code := input.words.extract 0 input.codeSize.toNat
  let pool := input.words.extract input.codeSize.toNat input.words.size
  match scan code pool with
  | none => ⟨255, #[]⟩
  | some (status, sites) =>
    let tag := match status with
      | .noReification => 0
      | .supported => 1
      | .invalidMarker => 2
      | .classReification => 3
      | .invokeDynamic => 4
    let words := sites.flatMap fun site =>
      [site.start.toUInt64, site.endPC.toUInt64, site.operation.toInt64.toUInt64,
       site.identifier.toUInt64, site.placeholderOpcode.toUInt64]
    ⟨tag, words.toArray⟩

end ParserProofs.Runtime.JVMReifiedBodyScan
