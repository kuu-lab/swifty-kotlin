import ParserProofs.ClassMemberLookupPlans

namespace ParserProofs.Runtime.OuterChainResolution

open ParserProofs.OuterChainResolution

structure ScanInput where
  words : Array UInt64
  allowSubtype : Bool

structure ScanResult where
  words : Array UInt64

private def decodeMatch : Nat → ReceiverMatch
  | 1 => .exact
  | 2 => .subtype
  | _ => .unrelated

private def decodeLoad (load : Nat) : Option Nat :=
  if load == 0 then none else some load

private def decodeNodes (words : Array UInt64) : Nat → Nat → Array Node → Option (Array Node)
  | 0, index, nodes => if index == words.size then some nodes else none
  | fuel + 1, index, nodes => do
    if index == words.size then return nodes
    let receiver ← words[index]?
    let kind ← words[index + 1]?
    let direct ← words[index + 2]?
    let outer ← words[index + 3]?
    let count ← words[index + 4]?
    let start := index + 5
    let endIndex := start + 2 * count.toNat
    if endIndex > words.size then none else
      let captures := (List.range count.toNat).map fun i =>
        Capture.mk words[start + 2 * i]!.toNat (decodeMatch words[start + 2 * i + 1]!.toNat)
      let node := Node.mk receiver.toNat (decodeMatch kind.toNat)
        (decodeLoad direct.toNat) (decodeLoad outer.toNat) captures
      decodeNodes words fuel endIndex (nodes.push node)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let plan := (decodeNodes input.words 65 0 #[]).bind fun nodes =>
    resolve input.allowSubtype [] nodes.toList
  match plan with
  | none => ⟨#[]⟩
  | some loads => ⟨#[1] ++ (loads.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.OuterChainResolution
