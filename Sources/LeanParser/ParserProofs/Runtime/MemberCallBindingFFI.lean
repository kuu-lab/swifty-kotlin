import ParserProofs.MemberCallCandidatePlans

set_option warningAsError true

namespace ParserProofs.Runtime.MemberCallBindingFFI

open ParserProofs.MemberCallBinding

@[extern "kswiftk_lean_member_call_binding_query"]
opaque query (context : USize) (kind : UInt8) (left right : UInt64) : UInt64

def readOwnerSupertypes (context : USize) (owner : UInt64) : List UInt64 := Id.run do
  let count := query context 1 owner 0
  let mut result := []
  for index in List.range count.toNat do
    result := query context 2 owner (UInt64.ofNat index) :: result
  return result.reverse

def readMemberCandidates (context : USize) (owner : UInt64) : List Candidate := Id.run do
  let count := query context 3 owner 0
  let mut result := []
  for index in List.range count.toNat do
    let symbol := query context 4 owner (UInt64.ofNat index)
    let imported := query context 5 symbol 0 != 0
    result := ({ symbol, owner := some owner, imported } : Candidate) :: result
  return result.reverse

def readExtensionCandidates (context : USize) : List Candidate := Id.run do
  let count := query context 6 0 0
  let mut result := []
  for index in List.range count.toNat do
    let symbol := query context 7 (UInt64.ofNat index) 0
    let flags := query context 8 (UInt64.ofNat index) 0
    let imported := query context 5 symbol 0 != 0
    result := ({
      symbol,
      owner := none,
      imported,
      isExtension := true,
      extensionArityMatches := flags &&& 1 != 0,
      extensionSubtypeMatches := flags &&& 2 != 0,
      extensionNominalMatches := flags &&& 4 != 0
    } : Candidate) :: result
  return result.reverse

def run (context : USize) (root : UInt64) (ownerLimit : UInt64) (nullableReceiver : UInt8)
    (nameIsNullOrEmpty : UInt8) (argumentCount : UInt64) : UInt64 := Id.run do
  let owners := bfsOwners (readOwnerSupertypes context) root ownerLimit.toNat
  let mut candidates := owners.flatMap (readMemberCandidates context ·)
  if nullableReceiver != 0 then
    candidates := candidates ++ readExtensionCandidates context
  let ordered := availableCandidates owners (nullableReceiver != 0) (nameIsNullOrEmpty != 0)
    argumentCount.toNat candidates
  match selectFirstCompatible ordered fun symbol => query context 9 symbol 0 != 0 with
  | some candidate => candidate.symbol
  | none => (18446744073709551615 : UInt64)

@[export kswiftk_lean_member_call_binding_compute]
def compute (context : USize) (root : UInt64) (ownerLimit : UInt64) (nullableReceiver : UInt8)
    (nameIsNullOrEmpty : UInt8) (argumentCount : UInt64) : UInt64 :=
  run context root ownerLimit nullableReceiver nameIsNullOrEmpty argumentCount

end ParserProofs.Runtime.MemberCallBindingFFI
