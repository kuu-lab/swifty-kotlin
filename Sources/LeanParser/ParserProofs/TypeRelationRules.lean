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

/-- The undecided contract. -/
inductive Verdict where
  | yes | no | undecided
  deriving DecidableEq

/-- Conjunction of tri-state verdicts for equality-style comparisons:
    negative dominates undecided (a definite mismatch is decisive). -/
def andVerdict : Verdict → Verdict → Verdict
  | .no, _ => .no
  | _, .no => .no
  | .undecided, _ => .undecided
  | _, .undecided => .undecided
  | _, _ => .yes

/-- Fueled structural equality as a verdict: fuel exhaustion is undecided,
    never a negative. -/
def tyEqV : Nat → Ty → Ty → Verdict
  | 0, _, _ => .undecided
  | fuel + 1, .nominal a aa na, .nominal b ab nb =>
      if a != b || na != nb || aa.length != ab.length then .no
      else (aa.zip ab).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes
  | _ + 1, .var a na, .var b nb => if a == b && na == nb then .yes else .no
  | fuel + 1, .fn pa ra na, .fn pb rb nb =>
      if na != nb || pa.length != pb.length then .no
      else
        andVerdict (tyEqV fuel ra rb)
          ((pa.zip pb).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes)
  | _ + 1, .errorTy, .errorTy => .yes
  | _ + 1, _, _ => .no

/-- Declared nominal edges. -/
structure NominalEnv where
  edges : List (Nat × Nat)

/-- Tri-state combination: a positive witness wins; undecided dominates a
    definite negative, so truncation is never laundered into `no`. -/
def combineVerdict : Verdict → Verdict → Verdict
  | .yes, _ => .yes
  | _, .yes => .yes
  | .undecided, _ => .undecided
  | _, .undecided => .undecided
  | _, _ => .no

/-- Nominal reachability through declared edges, bounded — undecided on
    exhaustion rather than negative. -/
def reachableV (env : NominalEnv) : Nat → Nat → Nat → Verdict
  | 0, sub, sup => if sub == sup then .yes else .undecided
  | fuel + 1, sub, sup =>
      if sub == sup then .yes
      else
        (env.edges.filter fun e => e.1 == sub).foldl
          (fun acc e => combineVerdict acc (reachableV env fuel e.2 sup)) .no

/-- Subtyping over the model. Error types are never related to anything —
    including themselves. Fuel exhaustion is undecided end-to-end: the
    structural comparisons are verdict-valued, so truncation cannot be
    laundered into a negative answer at any depth. -/
def subtype (env : NominalEnv) (fuel : Nat) : Ty → Ty → Verdict
  | .errorTy, _ => .no
  | _, .errorTy => .no
  | .nominal a argsA nA, .nominal b argsB nB =>
      if nA && !nB then .no
      else
        if a == b then
          -- Same nominal id: only the arguments decide. Reachability is
          -- reflexive, so falling through would accept mismatched arguments.
          if argsA.length != argsB.length then .no
          else (argsA.zip argsB).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes
        else
          match fuel with
          | 0 => .undecided
          | fuel' + 1 => reachableV env fuel' a b
  | .var a nA, .var b nB =>
      if a == b then
        if nA && !nB then .no else .yes
      else .no
  | .fn pA rA nA, .fn pB rB nB =>
      if nA && !nB then .no
      else
        if pA.length != pB.length then .no
        else
          andVerdict (tyEqV fuel rA rB)
            ((pA.zip pB).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes)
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
  simp [subtype, reachableV, combineVerdict]

/-- Function types: identical shape relates. -/
theorem fn_shape_refl :
    subtype ⟨[]⟩ 10
      (.fn [.nominal 1 [] false] (.nominal 2 [] false) false)
      (.fn [.nominal 1 [] false] (.nominal 2 [] false) false) = .yes := by
  simp [subtype, tyEqV, andVerdict]

/-- Regression: the same nominal id with DIFFERENT arguments is rejected —
    reflexive reachability must not accept mismatched arguments. -/
theorem same_nominal_mismatched_args_rejected :
    subtype ⟨[]⟩ 10
      (.nominal 1 [.nominal 2 [] false] false)
      (.nominal 1 [.nominal 3 [] false] false) = .no := by
  simp [subtype, tyEqV, andVerdict]

/-- Regression: exhausted fuel is undecided, not negative — deep in the
    comparison as well as at the top. -/
theorem deep_fuel_exhaustion_undecided :
    subtype ⟨[(1, 2)]⟩ 1
      (.nominal 1 [] false) (.nominal 2 [] false) ≠ Verdict.no := by
  simp [subtype, reachableV]

/-- Type variables relate only to themselves with compatible nullability. -/
theorem var_refl_and_mismatch :
    subtype ⟨[]⟩ 10 (.var 0 false) (.var 0 false) = .yes
    ∧ subtype ⟨[]⟩ 10 (.var 0 false) (.var 1 false) = .no
    ∧ subtype ⟨[]⟩ 10 (.var 0 true) (.var 0 false) = .no := ⟨rfl, rfl, rfl⟩

end ParserProofs
