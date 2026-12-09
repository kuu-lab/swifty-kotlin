import ParserProofs.LateinitIsInitialized

namespace ParserProofs.Runtime.LateinitIsInitializedFFI

open ParserProofs.LateinitIsInitialized

@[extern "kswiftk_lean_lateinit_is_initialized_query"]
opaque readFact (context : USize) (kind : UInt8) (id : UInt64) : IO UInt64

def queryCode : Query → UInt8
  | .valueIsKProperty0 => 0
  | .isUnbound => 1
  | .propertyFlags => 2
  | .owner => 3
  | .declaringFile => 4
  | .parent => 5

@[export kswiftk_lean_lateinit_is_initialized_compute]
def compute (context : USize) (literal : UInt8) (file scope : UInt64)
    (count : USize) : IO UInt8 := do
  match ← decide (literal != 0) file scope count.toNat
      (fun kind id => readFact context (queryCode kind) id) with
  | .deferToMemberLookup => return 0
  | .accept => return 1
  | .requiresPropertyLiteral => return 2
  | .requiresLateinitProperty => return 3
  | .inaccessibleBackingField => return 4

end ParserProofs.Runtime.LateinitIsInitializedFFI
