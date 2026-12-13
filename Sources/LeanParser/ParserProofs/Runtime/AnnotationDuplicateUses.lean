import ParserProofs.AnnotationRepeatability

open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationDuplicateUses

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  duplicates : Array UInt64

/- Input words alternate between the resolved symbol ID and the normalized
   use-site ID. The output has one Boolean word for each input pair. -/
-- @describe word
def run (input : ScanInput) : ScanResult :=
  let uses := (Array.range (input.words.size / 2)).map fun index =>
    (input.words.getD (2 * index) 0, input.words.getD (2 * index + 1) 0)
  ⟨(duplicateMask uses).map fun duplicate => if duplicate then 1 else 0⟩

end ParserProofs.Runtime.AnnotationDuplicateUses
