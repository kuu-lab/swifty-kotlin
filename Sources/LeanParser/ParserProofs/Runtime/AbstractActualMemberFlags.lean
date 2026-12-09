import ParserProofs.AbstractActualMemberFlags

namespace AbstractActualMemberFlags.FFI

private def Query.code : AbstractActualMemberFlags.Query → UInt8
  | .expectCount => 0
  | .actualCount => 1
  | .expectDeclaration => 2
  | .expectHasSignature => 3
  | .expectName => 4
  | .actualName => 5
  | .actualDeclaration => 6
  | .signaturesMatch => 7
  | .inheritAbstract => 8

@[extern "kswiftk_lean_query_abstract_actual_member_flags"]
private opaque query (context : USize) (stage : UInt8) (expected actual : USize) : IO USize

@[export kswiftk_lean_inherit_abstract_actual_member_flags]
def run (context : USize) (expectClass actualClass expectAbstract actualAbstract : UInt8) : IO Unit :=
  inheritFlags (fun stage expected actual => do
    return (← query context (Query.code stage) expected.toUSize actual.toUSize).toNat)
    (expectClass != 0) (actualClass != 0) (expectAbstract != 0) (actualAbstract != 0)

end AbstractActualMemberFlags.FFI
