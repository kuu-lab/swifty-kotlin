namespace ParserProofs.ConstantFloatingPointComparison

inductive Format where
  | binary32
  | binary64

def Format.signMask : Format → UInt64
  | .binary32 => 0x80000000
  | .binary64 => 0x8000000000000000

def Format.infinityMagnitude : Format → UInt64
  | .binary32 => 0x7f800000
  | .binary64 => 0x7ff0000000000000

def magnitude (format : Format) (bits : UInt64) : UInt64 :=
  bits &&& (format.signMask - 1)

def isNaN (format : Format) (bits : UInt64) : Bool :=
  magnitude format bits > format.infinityMagnitude

def orderKey (format : Format) (bits : UInt64) : UInt64 :=
  let sign := format.signMask
  let absBits := magnitude format bits
  if bits &&& sign == 0 then sign + absBits else sign - 1 - absBits

def totalOrder (format : Format) (lhs rhs : UInt64) : Ordering :=
  if isNaN format lhs then
    if isNaN format rhs then .eq else .gt
  else if isNaN format rhs then .lt
  else compare (orderKey format lhs) (orderKey format rhs)

inductive Semantics where
  | ieee754
  | constantEvaluation

def order (semantics : Semantics) (format : Format) (lhs rhs : UInt64) : Option Ordering :=
  match semantics with
  | .constantEvaluation => some (totalOrder format lhs rhs)
  | .ieee754 =>
    if isNaN format lhs || isNaN format rhs then none
    else if magnitude format lhs == 0 && magnitude format rhs == 0 then some .eq
    else some (compare (orderKey format lhs) (orderKey format rhs))

inductive Comparison where
  | equal | notEqual | lessThan | lessOrEqual | greaterThan | greaterOrEqual

def Comparison.matches (op : Comparison) (relation : Option Ordering) : Bool :=
  match op with
  | .equal => relation == some .eq
  | .notEqual => relation != some .eq
  | .lessThan => relation == some .lt
  | .lessOrEqual => relation == some .lt || relation == some .eq
  | .greaterThan => relation == some .gt
  | .greaterOrEqual => relation == some .gt || relation == some .eq

end ParserProofs.ConstantFloatingPointComparison
