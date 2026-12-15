import ParserProofs.PlatformInterop

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.IntroducedAtPlans

open ParserProofs.IntroducedAtPlans

example : overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩] 2 false =
  [⟨[0], true⟩, ⟨[0,1], true⟩] := by decide

example : overloadPlans [⟨0,true,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩, ⟨0,false,false⟩] 2 false =
  [⟨[0,3], true⟩, ⟨[0,1,3], true⟩] := by decide

example : overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨0,true,false⟩] 1 true =
  [⟨[0,1], false⟩, ⟨[0], false⟩] := by decide

example : overloadPlans [⟨1,true,true⟩] 1 false = [] := by decide

end ParserProofs.Tests.IntroducedAtPlans
end

section
namespace ParserProofs.Tests.IntroducedAtVersion

open ParserProofs.IntroducedAtVersion

example : compareVersions ("1rc1".toUTF8.data.toList) ("1cr1".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("1a".toUTF8.data.toList) ("1alpha".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("1.0".toUTF8.data.toList) ("1.0.0".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("0000000000000000000000000000000000000002".toUTF8.data.toList) ("10".toUTF8.data.toList) = -1 := by decide +kernel
example : compareVersions ("1rc1".toUTF8.data.toList) ("1ga".toUTF8.data.toList) = -1 := by decide +kernel
example : compareVersions ("1zz".toUTF8.data.toList) ("1".toUTF8.data.toList) = -1 := by decide +kernel

end ParserProofs.Tests.IntroducedAtVersion
end
