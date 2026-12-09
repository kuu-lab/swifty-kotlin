namespace ParserProofs.StdlibDelegateFactory

inductive Shape where
  | other
  | bareName
  | bareCall
  | memberCall
  | callOfMember
  deriving DecidableEq

inductive Kind where
  | custom
  | lazy
  | observable
  | vetoable
  | notNull
  deriving DecidableEq

def select : Shape → Kind → Kind
  | .bareName, .lazy => .lazy
  | .bareCall, kind => kind
  | .memberCall, .observable | .callOfMember, .observable => .observable
  | .memberCall, .vetoable | .callOfMember, .vetoable => .vetoable
  | .memberCall, .notNull | .callOfMember, .notNull => .notNull
  | _, _ => .custom

theorem bareName_isLazy_iff (kind : Kind) :
    select .bareName kind = .lazy ↔ kind = .lazy := by
  cases kind <;> simp [select]

theorem memberCall_matchesWrappedCall (kind : Kind) :
    select .memberCall kind = select .callOfMember kind := by
  cases kind <;> rfl

theorem selectsLazy_iff (shape : Shape) (kind : Kind) :
    select shape kind = .lazy ↔ (shape = .bareName ∨ shape = .bareCall) ∧ kind = .lazy := by
  cases shape <;> cases kind <;> simp [select]

end ParserProofs.StdlibDelegateFactory
