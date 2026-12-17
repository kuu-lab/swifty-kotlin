namespace ParserProofs.ArrayClassLiteral

/-!
The root nullability word is 1 for non-null and 0 otherwise. What follows is
the type spine: an Array (0) or another class (1) followed by its argument
count, a type parameter (2) followed by its reified flag, or a single word
for a builtin (3), a star projection (4), or an unsupported type (5).
For Array, a typed projection contributes the spine of its argument.
-/

private def concreteElement : List UInt64 → Bool
  | 0 :: 1 :: element => concreteElement element
  | [1, 0] | [2, 1] | [3] => true
  | _ => false

def accepts : List UInt64 → Bool
  | 1 :: 0 :: 1 :: element => concreteElement element
  | _ => false

theorem nonNullArray (element : List UInt64) :
    accepts (1 :: 0 :: 1 :: 0 :: 1 :: element) = accepts (1 :: 0 :: 1 :: element) := rfl

theorem nullableRootRejected (spine : List UInt64) :
    accepts (0 :: spine) = false := rfl

end ParserProofs.ArrayClassLiteral
