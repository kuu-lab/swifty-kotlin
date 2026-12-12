import ParserProofs.ConstantFloatingPointComparison

namespace ParserProofs.Tests.ConstantFloatingPointComparison

open ParserProofs.ConstantFloatingPointComparison

theorem totalOrder_nan_equal {format : Format} {lhs rhs : UInt64}
    (left : isNaN format lhs = true) (right : isNaN format rhs = true) :
    totalOrder format lhs rhs = .eq := by
  simp [totalOrder, left, right]

theorem totalOrder_nan_last {format : Format} {lhs rhs : UInt64}
    (left : isNaN format lhs = true) (right : isNaN format rhs = false) :
    totalOrder format lhs rhs = .gt ∧ totalOrder format rhs lhs = .lt := by
  simp [totalOrder, left, right]

theorem ieee_nan_unordered {format : Format} {lhs rhs : UInt64}
    (nan : (isNaN format lhs || isNaN format rhs) = true) :
    order .ieee754 format lhs rhs = none := by
  simp [order, nan]

theorem unordered_only_matches_inequality (op : Comparison) :
    op.matches none = true ↔ op = .notEqual := by
  cases op <;> simp [Comparison.matches]

theorem const_signed_zero_order (format : Format) :
    order .constantEvaluation format format.signMask 0 = some .lt ∧
    order .constantEvaluation format 0 format.signMask = some .gt := by
  cases format <;> decide

theorem ieee_signed_zero_equal (format : Format) :
    order .ieee754 format format.signMask 0 = some .eq ∧
    order .ieee754 format 0 format.signMask = some .eq := by
  cases format <;> decide

theorem infinities_bound_finite_endpoints (format : Format) (semantics : Semantics) :
    let infinity := format.infinityMagnitude
    let sign := format.signMask
    order semantics format (sign ||| infinity) (sign ||| (infinity - 1)) = some .lt ∧
    order semantics format (infinity - 1) infinity = some .lt ∧
    order semantics format infinity infinity = some .eq := by
  cases format <;> cases semantics <;> decide

theorem smallest_subnormals_order (format : Format) (semantics : Semantics) :
    order semantics format (format.signMask ||| 1) format.signMask = some .lt ∧
    order semantics format 0 1 = some .lt := by
  cases format <;> cases semantics <;> decide

end ParserProofs.Tests.ConstantFloatingPointComparison
