namespace ParserProofs.MethodIdentity

abbrev Shape := UInt64

def tag (shape : Shape) : UInt64 := shape &&& 255
def nullability (shape : Shape) : UInt64 := (shape >>> 8) &&& 3
def nullableMatch (lhs rhs : Shape) : Bool :=
  nullability lhs == nullability rhs || nullability lhs == 2 || nullability rhs == 2

def interfaceWildcard (allowed : Bool) (rhs : Shape) : Bool :=
  allowed && tag rhs == 6

def unitMatch (lhs rhs : Shape) : Bool :=
  (nullability lhs == 2) != (nullability rhs == 2)

def projectionTag (arg : UInt64) : UInt64 := arg >>> 32

def projectionsMatch (lhs rhs : UInt64) : Bool :=
  projectionTag lhs == projectionTag rhs && projectionTag lhs < 4

theorem interfaceWildcard_requires_type_parameter {allowed : Bool} {rhs : Shape}
    (accepted : interfaceWildcard allowed rhs = true) : tag rhs = 6 := by
  exact beq_iff_eq.mp (Bool.and_eq_true_iff.mp accepted).2

theorem nullable_unit_distinct_from_unit : unitMatch 1 257 = false := by decide
theorem platform_unit_matches_both : unitMatch 513 1 = true ∧ unitMatch 513 257 = true := by decide
theorem conflicting_projections_do_not_match : projectionsMatch ((4 : UInt64) <<< 32) ((4 : UInt64) <<< 32) = false := by decide

end ParserProofs.MethodIdentity
