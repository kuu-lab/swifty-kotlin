import ParserProofs.EffectiveSAM

namespace ParserProofs.Runtime.EffectiveSAMFFI

@[extern "kswiftk_lean_sam_read_concrete_key"]
opaque readConcreteKey (context index : USize) : UInt64

@[extern "kswiftk_lean_sam_query"]
opaque query (context : USize) (kind : UInt8) (first second : UInt64) : IO UInt64

@[export kswiftk_lean_sam_compute]
def compute (context concreteCount candidateCount : USize) : IO UInt64 := do
  let mut covered : Std.HashSet Nat := {}
  for i in [:concreteCount.toNat] do
    covered := covered.insert (readConcreteKey context (USize.ofNat i)).toNat
  let selected ← EffectiveSAM.select covered candidateCount.toNat
    (fun i => do
      let row ← query context 0 i.toUInt64 0
      return ⟨(row >>> 1).toNat, (row &&& 1) != 0⟩)
    (fun i => do
      let value ← query context 1 i.toUInt64 0
      return if value == 0 then none else some (value.toNat - 1))
    (fun newOwner oldOwner => do
      return (← query context 2 newOwner.toUInt64 oldOwner.toUInt64) != 0)
  return (selected.map (· + 1)).getD 0 |>.toUInt64

end ParserProofs.Runtime.EffectiveSAMFFI
