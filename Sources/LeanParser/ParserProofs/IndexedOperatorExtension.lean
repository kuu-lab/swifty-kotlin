namespace ParserProofs.IndexedOperatorExtension

inductive Tier where
  | local | member | scoped | synthetic | bundled
  deriving DecidableEq

def firstTier (nonempty : Tier → Bool) : Option Tier :=
  [.local, .member, .scoped, .synthetic, .bundled].find? nonempty

def firstMemberGroup (nonempty : Nat → Bool) (index : Nat) : Nat → Option Nat
  | 0 => none
  | remaining + 1 =>
    if nonempty index then some index else firstMemberGroup nonempty (index + 1) remaining

inductive CandidateKind where
  | ordinary | member | synthetic
  deriving DecidableEq

inductive CandidateFact where
  | isOperatorFunction | hasMemberOwner | isSynthetic | isImported | hasPropertyParent
  | declaresReceiver | isHidden | isAccessible | isReplacedExpect | receiverMatches
  | isDslBlocked | isViable

def eligible (kind : CandidateKind) (hasCall : Bool) (query : CandidateFact → Bool) : Bool :=
  (kind != .synthetic ||
    (query .isSynthetic && !query .isImported && !query .hasPropertyParent)) &&
  query .isOperatorFunction &&
  (kind != .member || query .hasMemberOwner) &&
  query .declaresReceiver && !query .isHidden && query .isAccessible && !query .isReplacedExpect &&
  query .receiverMatches &&
  (kind != .member || !query .isDslBlocked) &&
  (kind == .member || !hasCall || query .isViable)

theorem local_precedes_all (nonempty : Tier → Bool) (h : nonempty .local = true) :
    firstTier nonempty = some .local := by
  simp [firstTier, List.find?, h]

theorem member_precedes_fallbacks (nonempty : Tier → Bool)
    (localEmpty : nonempty .local = false) (member : nonempty .member = true) :
    firstTier nonempty = some .member := by
  simp [firstTier, List.find?, localEmpty, member]

theorem bundled_requires_empty_higher_tiers (nonempty : Tier → Bool) :
    firstTier nonempty = some .bundled ↔
      nonempty .local = false ∧ nonempty .member = false ∧ nonempty .scoped = false ∧
      nonempty .synthetic = false ∧ nonempty .bundled = true := by
  cases hl : nonempty .local <;> cases hm : nonempty .member <;>
    cases hc : nonempty .scoped <;> cases hs : nonempty .synthetic <;>
    cases hb : nonempty .bundled <;> simp [firstTier, List.find?, hl, hm, hc, hs, hb]

theorem first_viable_member_group (nonempty : Nat → Bool) (index remaining : Nat)
    (h : nonempty index = true) :
    firstMemberGroup nonempty index (remaining + 1) = some index := by
  simp [firstMemberGroup, h]

theorem skip_empty_member_group (nonempty : Nat → Bool) (index remaining : Nat)
    (h : nonempty index = false) :
    firstMemberGroup nonempty index (remaining + 1) =
      firstMemberGroup nonempty (index + 1) remaining := by
  simp [firstMemberGroup, h]

theorem reject_dsl_blocked_member (hasCall : Bool) (query : CandidateFact → Bool)
    (h : query .isDslBlocked = true) : eligible .member hasCall query = false := by
  simp [eligible, h]

theorem reject_imported_synthetic (hasCall : Bool) (query : CandidateFact → Bool)
    (h : query .isImported = true) : eligible .synthetic hasCall query = false := by
  simp [eligible, h]

theorem reject_nonviable_ordinary_call (query : CandidateFact → Bool)
    (h : query .isViable = false) : eligible .ordinary true query = false := by
  simp [eligible, h]

theorem member_eligibility_independent_of_call (hasCall : Bool) (query : CandidateFact → Bool) :
    eligible .member hasCall query = eligible .member false query := by
  simp [eligible]

end ParserProofs.IndexedOperatorExtension
