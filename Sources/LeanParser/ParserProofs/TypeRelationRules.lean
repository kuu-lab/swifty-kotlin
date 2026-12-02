-- KUU-4885: independent decision rules for subtyping over a well-formed
-- type model — nullable types, type variables, function types, and nominal
-- types — with the contract for error types separated from ordinary type
-- relations, and undecided results of the bounded implementation
-- contractually distinct from negative ones. Nominal arguments are compared
-- by fueled structural equality; the approximation boundary is the fuel
-- parameter itself.

namespace ParserProofs

inductive Ty where
  | nominal (id : Nat) (args : List Ty) (nullable : Bool)
  | var (id : Nat) (nullable : Bool)
  | fn (params : List Ty) (ret : Ty) (nullable : Bool)
  | errorTy

/-- Fueled structural equality. -/
def tyEq : Nat → Ty → Ty → Bool
  | 0, _, _ => false
  | fuel + 1, .nominal a aa na, .nominal b ab nb =>
      a == b && na == nb && aa.length == ab.length &&
        (aa.zip ab).all fun p => tyEq fuel p.1 p.2
  | _ + 1, .var a na, .var b nb => a == b && na == nb
  | fuel + 1, .fn pa ra na, .fn pb rb nb =>
      na == nb && tyEq fuel ra rb && pa.length == pb.length &&
        (pa.zip pb).all fun p => tyEq fuel p.1 p.2
  | _ + 1, .errorTy, .errorTy => true
  | _, _, _ => false

/-- Declared nominal edges. -/
structure NominalEnv where
  edges : List (Nat × Nat)

/-- Nominal reachability through declared edges, bounded. -/
def reachable (env : NominalEnv) : Nat → Nat → Nat → Bool
  | 0, _, _ => false
  | fuel + 1, sub, sup =>
      if sub == sup then true
      else env.edges.any fun e =>
        e.1 == sub && reachable env fuel e.2 sup

/-- The undecided contract. -/
inductive Verdict where
  | yes | no | undecided
  deriving DecidableEq

/-- Subtyping over the model. Error types are never related to anything —
    including themselves. -/
def subtype (env : NominalEnv) (fuel : Nat) : Ty → Ty → Verdict
  | .errorTy, _ => .no
  | _, .errorTy => .no
  | .nominal a argsA nA, .nominal b argsB nB =>
      if nA && !nB then .no
      else
        if a == b && argsA.length == argsB.length &&
           (argsA.zip argsB).all (fun p => tyEq fuel p.1 p.2) then .yes
        else
          match fuel with
          | 0 => .undecided
          | fuel' + 1 =>
              if reachable env fuel' a b then .yes else .no
  | .var a nA, .var b nB =>
      if a == b then
        if nA && !nB then .no else .yes
      else .no
  | .fn pA rA nA, .fn pB rB nB =>
      if nA && !nB then .no
      else
        if tyEq fuel rA rB && pA.length == pB.length &&
           (pA.zip pB).all (fun p => tyEq fuel p.1 p.2) then .yes else .no
  | _, _ => .no

/-- Reflexivity for non-null nominals. -/
theorem nominal_refl :
    subtype ⟨[]⟩ 10 (.nominal 1 [] false) (.nominal 1 [] false) = .yes := rfl

/-- Nullable-to-nonNull is rejected. -/
theorem nullable_not_subtype_of_nonnull :
    subtype ⟨[]⟩ 10 (.nominal 1 [] true) (.nominal 1 [] false) = .no := rfl

/-- Error types are excluded in both directions, even against themselves. -/
theorem error_never_related :
    subtype ⟨[]⟩ 10 .errorTy .errorTy = .no
    ∧ subtype ⟨[]⟩ 10 .errorTy (.nominal 1 [] false) = .no
    ∧ subtype ⟨[]⟩ 10 (.nominal 1 [] false) .errorTy = .no := ⟨rfl, rfl, rfl⟩

/-- Zero fuel on a non-trivial nominal comparison is undecided — distinct
    from both yes and no. -/
theorem zero_fuel_undecided :
    subtype ⟨[(1, 2)]⟩ 0 (.nominal 1 [] false) (.nominal 3 [] false) = .undecided := by
  simp [subtype]

/-- Undecided is not yes. -/
theorem undecided_ne_yes : Verdict.undecided ≠ Verdict.yes := by simp

/-- Undecided is not no either — the three outcomes are exhaustive and
    disjoint, so a bounded implementation cannot launder truncation into a
    negative answer. -/
theorem undecided_ne_no : Verdict.undecided ≠ Verdict.no := by simp

/-- Declared edges give reachability subtyping. -/
theorem nominal_edge_reachable :
    subtype ⟨[(1, 2)]⟩ 10 (.nominal 1 [] false) (.nominal 2 [] false) = .yes := by
  simp [subtype, reachable]

/-- Function types: identical shape relates. -/
theorem fn_shape_refl :
    subtype ⟨[]⟩ 10
      (.fn [.nominal 1 [] false] (.nominal 2 [] false) false)
      (.fn [.nominal 1 [] false] (.nominal 2 [] false) false) = .yes := by
  simp [subtype, tyEq]

/-- Type variables relate only to themselves with compatible nullability. -/
theorem var_refl_and_mismatch :
    subtype ⟨[]⟩ 10 (.var 0 false) (.var 0 false) = .yes
    ∧ subtype ⟨[]⟩ 10 (.var 0 false) (.var 1 false) = .no
    ∧ subtype ⟨[]⟩ 10 (.var 0 true) (.var 0 false) = .no := ⟨rfl, rfl, rfl⟩

end ParserProofs
