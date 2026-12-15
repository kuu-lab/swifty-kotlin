import ParserProofs.PlatformInterop

namespace ParserProofs.Tests.IntroducedAtVersion

open ParserProofs.IntroducedAtVersion

example : compareVersions ("1rc1".toUTF8.data.toList) ("1cr1".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("1a".toUTF8.data.toList) ("1alpha".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("1.0".toUTF8.data.toList) ("1.0.0".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("0000000000000000000000000000000000000002".toUTF8.data.toList) ("10".toUTF8.data.toList) = -1 := by decide +kernel
example : compareVersions ("1rc1".toUTF8.data.toList) ("1ga".toUTF8.data.toList) = -1 := by decide +kernel
example : compareVersions ("1zz".toUTF8.data.toList) ("1".toUTF8.data.toList) = -1 := by decide +kernel

end ParserProofs.Tests.IntroducedAtVersion
