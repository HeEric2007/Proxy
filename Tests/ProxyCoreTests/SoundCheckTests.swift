import Testing
@testable import ProxyCore

@MainActor @Test func meterRisesFallsAndRemembersSound() {
    var side = SoundCheck.Side()
    SoundCheck.update(&side, with: 0, heardAbove: 0.01)
    #expect(side.level == 0 && !side.wasHeard)
    SoundCheck.update(&side, with: 0.1, heardAbove: 0.01)
    #expect(side.level > 0.6 && side.wasHeard)
    for _ in 0..<40 { SoundCheck.update(&side, with: 0, heardAbove: 0.01) }
    #expect(side.level == 0 && side.wasHeard)
}
