import ParserProofs.ReflectionTypePlanning

namespace ParserProofs.Tests.LocalKClassCastName

open ParserProofs.LocalKClassCastName

private def target : Declaration := ⟨30, -1, ⟨1, 8, 10⟩, false, true⟩

private def owner (id start finish : Int) (file : Int := 1) (parent : Int := -1) : Declaration :=
  ⟨id, parent, ⟨file, start, finish⟩, true, false⟩

private def sibling (id start finish : Int) (file : Int := 1) : Declaration :=
  ⟨id, -1, ⟨file, start, finish⟩, false, true⟩

example : plan target [owner 1 0 25, owner 5 3 20, owner 4 3 20, owner 2 8 10 2,
    owner 3 8 10 1 30, target] = some (4, 1) := by decide

example : plan target [owner 4 3 20, owner 5 3 20] = some (4, 1) := by decide

example : plan target [owner 4 3 20, sibling 10 3 8, sibling 11 8 9, sibling 12 9 10,
    sibling 13 3 8 2, sibling 14 1 6, sibling 15 4 21, target] = some (4, 2) := by decide

example : plan target [owner 4 3 20 2] = none := by decide

example : plan { target with anonymous := false } [owner 4 3 20, sibling 10 3 8]
    = some (4, 0) := by decide

example : render ["sample", "外側", "inner"] "地元" 0 = some "sample.外側.inner$地元" := by decide

example : render ["owner"] "anonymous" 12 = some "owner$12" := by decide

example : render [""] "Local" 0 = none := by decide

end ParserProofs.Tests.LocalKClassCastName
