import Testing
@testable import IntentCore

// SEC-4: what each kind of field lets through before anything is sent.

@Suite("Input rules")
struct InputRuleTests {
    @Test func textCapsLengthAndDropsInvisibleCharacters() {
        #expect(InputRule.text(max: 5).clean("abcdefgh") == "abcde")
        #expect(InputRule.text(max: 50).clean("ad\u{200B}min\u{202E}") == "admin")
        #expect(InputRule.text(max: 50).clean("line one\nline two") == "line one\nline two")
        #expect(InputRule.text(max: 50).clean("x\u{0000}y") == "xy")
        // Capped in UTF-16 units like the server: each pizza emoji is two, never split.
        #expect(InputRule.text(max: 5).clean("🍕🍕🍕") == "🍕🍕")
        #expect(InputRule.capUTF16("ab🍕", max: 3) == "ab")
        #expect(InputRule.capUTF16(String(repeating: "🍕", count: 200), max: 300).utf16.count == 300)
    }

    @Test func nameKeepsLettersOnly() {
        let rule = InputRule.name(max: FieldLimits.maxProfileName)
        #expect(rule.clean("Jakob") == "Jakob")
        #expect(rule.clean("Åsa-Zoë O'Neil") == "Åsa-Zoë O'Neil")
        #expect(rule.clean("José") == "José")
        #expect(rule.clean("Jakob 💪🔥") == "Jakob ")
        #expect(rule.clean("R2D2!") == "RD")
        #expect(rule.clean("Ali\u{200B}ce") == "Alice")
        #expect(rule.clean("Maximilian-Alexander Johansson") == "Maximilian-Alexander")
        #expect(FieldLimits.maxProfileName == 20)
        #expect(InputRule.normalizedName("  Jakob   Freij ") == "Jakob Freij")
        #expect(InputRule.normalizedName("Jakob ") == "Jakob")
        #expect(InputRule.normalizedName(" ") == nil)
        #expect(InputRule.normalizedName("-'") == nil)
        #expect(InputRule.normalizedName("") == nil)
    }

    @Test func integerKeepsDigitsOnly() {
        #expect(InputRule.integer(maxDigits: 3).clean("-27") == "27")
        #expect(InputRule.integer(maxDigits: 3).clean("12345") == "123")
        #expect(InputRule.integer(maxDigits: 6).clean("8,000 steps") == "8000")
        #expect(InputRule.integer(maxDigits: 3).clean("٣٤") == "")
    }

    @Test func decimalKeepsOnePointAndTwoDecimals() {
        #expect(InputRule.decimal(maxDigits: 4).clean("82,5") == "82.5")
        #expect(InputRule.decimal(maxDigits: 4).clean("82.555") == "82.55")
        #expect(InputRule.decimal(maxDigits: 4).clean("1.2.3") == "1.23")
        #expect(InputRule.decimal(maxDigits: 4).clean("-80kg") == "80")
        #expect(InputRule.decimal(maxDigits: 4).clean("123456") == "1234")
        #expect(InputRule.decimal(maxDigits: 4).clean("82.") == "82.")
    }

    @Test func numberRuleFollowsTheLimit() {
        #expect(InputRule.number(FieldLimits.age) == .integer(maxDigits: 3))
        #expect(InputRule.number(FieldLimits.weight(unit: "kg")) == .decimal(maxDigits: 3))
        #expect(InputRule.number(FieldLimits.weight(unit: "lbs")) == .decimal(maxDigits: 3))
        #expect(FieldLimits.loggedSetRepsRule.clean("150") == "15")
        #expect(InputRule.number(FieldLimits.steps) == .integer(maxDigits: 6))
        #expect(InputRule.number(FieldLimits.dailyCalorieTarget) == .integer(maxDigits: 5))
    }
}
