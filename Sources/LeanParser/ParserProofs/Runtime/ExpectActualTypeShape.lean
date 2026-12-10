import ParserProofs.ExpectActualTypeShape

namespace ParserProofs.Runtime.ExpectActualTypeShape

@[export kswiftk_lean_match_expect_actual_type_shape]
def run (words : Array UInt64) : UInt8 :=
  if ParserProofs.ExpectActualTypeShape.matchWords words then 1 else 0

end ParserProofs.Runtime.ExpectActualTypeShape
