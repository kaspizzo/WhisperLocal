import XCTest
@testable import WhisperLocal

final class AddressFormTests: XCTestCase {
    func testRejectsChangesInEitherDirection() {
        let pairs = [
            ("Bring bitte die Unterlagen mit.", "Bringen Sie bitte die Unterlagen mit."),
            ("Kannst du morgen kommen?", "Können Sie morgen kommen?"),
            ("Ich schicke dir eine Mail.", "Ich schicke Ihnen eine Mail."),
            ("Danke für deine Antwort!", "Danke für Ihre Antwort!"),
            ("Hast Du Zeit?", "Haben sie Zeit?"),
            ("Seid ihr dabei?", "Sind Sie dabei?"),
            ("Wie geht es euch?", "Wie geht es dir?"),
            ("Wir treffen uns am Donnerstag. Bitte bring die Unterlagen mit.",
             "Am Donnerstag treffen Sie sich und bringen die Unterlagen mit.")
        ]
        for (a, b) in pairs {
            XCTAssertEqual(AddressForm.checked(b, original: a), a)
            XCTAssertEqual(AddressForm.checked(a, original: b), b)
        }
    }

    func testPreservesUsefulEditsAndSkipsEmptyOutput() {
        for (a, b) in [
            ("ähm du hast deine Mappe vergessen", "Du hast deine Mappe vergessen."),
            ("können Sie kurz kommen", "Können Sie kurz kommen?"),
            ("how are you", "How are you?"),
            ("ich habe sie getroffen", "Ich habe sie getroffen.")
        ] {
            XCTAssertEqual(AddressForm.checked(b, original: a), b)
            XCTAssertEqual(AddressForm.checked("  ", original: a), a)
        }
    }
}
