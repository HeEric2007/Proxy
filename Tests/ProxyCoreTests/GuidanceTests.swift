import Testing
@testable import ProxyCore

@Test func parsesEverySection() {
    let guidance = Guidance(reply: """
    REPLY: It is a team of 12.
    SAY: Why unlevered?
    TERMS: - Unlevered: before debt payments
    MEANT: They described a blended rate.
    WRONG:
    - Levered cash flow: it should be unlevered.
    - Tax: left out.
    WEAK: none
    AGAIN: Better: you named both parts.
    HELP: Think about who that cash belongs to, then try again.
    **BETTER:** WACC discounts unlevered cash flow.
    COVERED: 1, 3
    """)
    #expect(guidance.reply == "It is a team of 12.")
    #expect(guidance.sayNext == "Why unlevered?")
    #expect(guidance.incorrect == "- Levered cash flow: it should be unlevered.\n- Tax: left out.")
    #expect(guidance.weak.isEmpty)
    #expect(guidance.terms == "- Unlevered: before debt payments")
    #expect(guidance.again == "Better: you named both parts.")
    #expect(guidance.help == "Think about who that cash belongs to, then try again.")
    #expect(guidance.better == "WACC discounts unlevered cash flow.")
    #expect(guidance.covered == [1, 3])
}

@Test func parsesAReplyThatIsStillArriving() {
    let guidance = Guidance(reply: "SAY: Why unlevered?\nMEANT: They descr")
    #expect(guidance.sayNext == "Why unlevered?")
    #expect(guidance.meaning == "They descr")
    #expect(guidance.incorrect.isEmpty)
}

@Test func aMissingSectionDoesNotHideTheOthers() {
    #expect(!Guidance(reply: "SAY: Why?\nTERMS: none\nMEANT:").hasFeedback)
    #expect(Guidance(reply: "SAY: Why?\nWEAK: - Skipped the discount rate.").hasFeedback)
}
