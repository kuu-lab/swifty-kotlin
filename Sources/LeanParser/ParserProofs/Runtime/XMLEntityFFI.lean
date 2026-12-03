import ParserProofs.XMLEntity

set_option warningAsError true

namespace ParserProofs.Runtime.XMLEntityFFI

open ParserProofs.XMLEntity

@[extern "kswiftk_lean_xml_entity_scalar_at"]
opaque scalarAt (buffer index : USize) : UInt32

def makeInput (buffer count : USize) : ScalarInput :=
  ⟨count.toNat, fun index => (scalarAt buffer index.toUSize).toNat⟩

def statusCode : EntityStatus → Nat
  | .success => 0
  | .missingSemicolon => 1
  | .unknownEntity => 2
  | .notEntity => 3

@[export kswiftk_lean_xml_entity_decode]
def decode (buffer count start : USize) : Array Nat :=
  let plan := decodeEntityAt (makeInput buffer count) start.toNat
  #[statusCode plan.status, plan.scalar, plan.next]

end ParserProofs.Runtime.XMLEntityFFI
