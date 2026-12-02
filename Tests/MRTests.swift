import SwiftUI
import XCTest
@testable import MR

final class MRTests: XCTestCase {
    func testDecodeChatDetail() throws {
        let json = """
        {"chat": {"id": "chat_1", "title": "The Lantern Shop", "character_ids": ["char_1"], "leaf_id": "msg_3",
                  "appearance": {"bubble_style": "novel", "blur": 12, "user_color": "#112233"}, "generating": false,
                  "style": {"length": "long", "dialogue": 0.7}},
         "messages": [{"id": "msg_2", "role": "assistant", "content": "*Mira looks up.* \\"Hello.\\"", "speaker_id": "char_1",
                       "siblings": {"count": 2, "index": 1, "ids": ["a", "msg_2"]}, "usage": {"input": 2, "cache_read": 900, "plan": true}}],
         "has_more": false, "leaf_id": "msg_2"}
        """
        let d = try API.shared.decoder.decode(ChatDetail.self, from: Data(json.utf8))
        XCTAssertEqual(d.chat.characterIds, ["char_1"])
        XCTAssertEqual(d.chat.appearance?.bubbleStyle, "novel")
        XCTAssertEqual(d.chat.appearance?.userColor, "#112233")
        XCTAssertEqual(d.chat.style?["dialogue"]?.double, 0.7)
        XCTAssertEqual(d.messages.first?.siblings?.count, 2)
        XCTAssertEqual(d.messages.first?.usage?.cacheRead, 900)
    }

    func testDecodeDeletedDocsInSync() throws {
        let json = """
        {"server_time": 5, "characters": [{"id": "c1", "deleted": true, "updated": 4}, {"id": "c2", "name": "Vex"}],
         "personas": [], "lorebooks": [], "chats": []}
        """
        let s = try API.shared.decoder.decode(SyncResponse.self, from: Data(json.utf8))
        XCTAssertEqual(s.characters.count, 2)
        XCTAssertEqual(s.characters[0].deleted, true)
        XCTAssertEqual(s.characters[1].displayName, "Vex")
    }

    func testStyledTextRuns() {
        let a = StyledText.attributed("*She smiles.* \"Hi there.\" **Now.**", font: "system", size: 16, base: .white, action: .gray, dialogue: .yellow)
        let s = String(a.characters)
        XCTAssertEqual(s, "She smiles. \"Hi there.\" Now.")
        XCTAssertFalse(s.contains("*"))
    }

    func testHexRoundTrip() {
        XCTAssertEqual(Color(hex: "#E9B872").hex, "#E9B872")
        XCTAssertEqual(Color(hex: "abc").hex, "#AABBCC")
    }

    func testLoreEntryLenient() throws {
        let e = try API.shared.decoder.decode(LoreEntry.self, from: Data(#"{"keys": ["guild"], "content": "x"}"#.utf8))
        XCTAssertEqual(e.keys, ["guild"])
        XCTAssertFalse(e.id.isEmpty)
    }

    func testMonogramPathFits() {
        let r = CGRect(x: 0, y: 0, width: 200, height: 100)
        let b = MRMonogram().path(in: r).boundingRect
        XCTAssertGreaterThan(b.width, 150)
        XCTAssertLessThanOrEqual(b.maxX, 200.5)
        XCTAssertLessThanOrEqual(b.maxY, 100.5)
    }
}
