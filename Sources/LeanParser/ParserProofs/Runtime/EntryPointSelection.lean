import ParserProofs.EntryPointSelection

namespace ParserProofs.Runtime.EntryPointSelection

open ParserProofs.EntryPointSelection

structure ScanInput where
  bytes : ByteArray
  hasExplicit : UInt64
  candidateCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let explicit : Option (List UInt8) :=
    match bytes with
    | lo :: hi :: rest =>
      let length := uint16 lo hi
      if input.hasExplicit == 1 then some (rest.take length) else none
    | _ => none
  let explicitLength :=
    match bytes with
    | lo :: hi :: _ => uint16 lo hi
    | _ => 0
  let candidateBytes := (bytes.drop 2).drop explicitLength
  let candidates := parseCandidates candidateBytes input.candidateCount.toNat
  match choose candidates explicit with
  | some index => ⟨#[1, UInt64.ofNat index]⟩
  | none => ⟨#[0, 0]⟩

end ParserProofs.Runtime.EntryPointSelection
