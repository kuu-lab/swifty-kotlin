namespace ParserProofs.JVMValueClassConversion

inductive Plan where
  | identity
  | box (guardNull : Bool)
  | unbox (guardNull : Bool)
  | ordinary
  deriving DecidableEq, Repr

def plan (sameType sourceHasCarrier targetHasCarrier sourceNullable targetNullable : Bool) : Plan :=
  if sameType then .identity
  else if targetHasCarrier then .box targetNullable
  else if sourceHasCarrier then .unbox sourceNullable
  else .ordinary

theorem same_type (sourceHasCarrier targetHasCarrier sourceNullable targetNullable : Bool) :
    plan true sourceHasCarrier targetHasCarrier sourceNullable targetNullable = .identity := rfl

theorem target_carrier_first (sourceHasCarrier sourceNullable targetNullable : Bool) :
    plan false sourceHasCarrier true sourceNullable targetNullable = .box targetNullable := rfl

theorem source_carrier_without_target (sourceNullable targetNullable : Bool) :
    plan false true false sourceNullable targetNullable = .unbox sourceNullable := rfl

theorem no_carriers (sourceNullable targetNullable : Bool) :
    plan false false false sourceNullable targetNullable = .ordinary := rfl

end ParserProofs.JVMValueClassConversion
