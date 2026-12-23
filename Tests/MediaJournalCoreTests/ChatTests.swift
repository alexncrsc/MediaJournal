import Foundation
import Testing
@testable import MediaJournalCore

private let recs = "Uite ceva.\n```recomandari\n[{\"title\":\"Hereditary\",\"kind\":\"movie\",\"year\":2018,\"why\":\"horror\"},{\"title\":\"X\",\"kind\":\"greșit\",\"why\":\"\"},{\"title\":\"The Odyssey\",\"kind\":\"movie\",\"why\":\"\"},{\"title\":\"Undertale\",\"kind\":\"game\",\"why\":\"\"}]\n```"

@Suite struct ChatTests {
    @Test func parsesStream() throws {
        var p = StreamParser()
        let lines = [#"{"type":"system","subtype":"init","model":"claude-sonnet-5-6"}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"text"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Caut"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use","name":"WebSearch"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"secret"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"text"}}}"#,
            "gunoi", #"{"type":"result","is_error":false,"result":"gata"}"#]
        #expect(try lines.flatMap { try p.parse($0) } == [.model("claude-sonnet-5-6"), .text("Caut"), .searching, .text("\n\n"), .finished("gata")])
        #expect(p.finished)
    }
    @Test func mapsErrors() {
        var p = StreamParser()
        _ = try? p.parse(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1798057200}}"#)
        #expect(throws: ChatError.limit(Date(timeIntervalSince1970: 1_798_057_200))) {
            try p.parse(#"{"type":"result","is_error":true,"result":"You've hit your limit"}"#)
        }
        #expect(ChatError.classify("Not logged in · Please run /login") == .notLoggedIn)
        #expect(ChatError.classify("API Error: Unable to connect to API (ENOTFOUND)") == .offline)
    }
    @Test func extractsAndFiltersRecommendations() {
        let r = ChatPrompt.recommendations(recs)
        #expect(r.map(\.title) == ["Hereditary", "The Odyssey", "Undertale"])
        let lib = Library(items: [MediaItem(kind: .movie, title: "Odyssey", status: .finished), MediaItem(kind: .game, title: "Undertale", status: .onHold)])
        #expect(ChatPrompt.filtered(r, library: lib).map(\.title) == ["Hereditary", "Undertale"])
        #expect(ChatPrompt.visible(recs) == "Uite ceva.")
        #expect(ChatPrompt.visible("Text\n```reco") == "Text")
        #expect(ChatPrompt.recommendations("fără") == [])
    }
    @Test func promptHasLibraryAndConversation() {
        var i = MediaItem(kind: .movie, title: "Dune", status: .finished, rating: 9, years: [2026]); i.opinion = "super\ntare"
        let p = ChatPrompt.build(library: Library(items: [i]), messages: [ChatMessage(role: .user, text: "Ceva horror?")])
        #expect(p.contains("- Dune | Finished | nota 9/10 | ani: 2026 | părere: super tare") && p.contains("Utilizator: Ceva horror?"))
    }
    @Test func bucketList() {
        let r = ChatPrompt.recommendations(recs)
        var odyssey = MediaItem(kind: .movie, title: "The Odyssey", status: .finished, rating: 10); odyssey.wantsAgain = true
        var under = MediaItem(kind: .game, title: "Undertale", status: .dropped)
        #expect(ChatPrompt.filtered(r, library: Library(items: [odyssey, under])).map(\.title) == ["Hereditary", "The Odyssey"])
        under.wantsAgain = true
        let lib = Library(items: [odyssey, under, MediaItem(kind: .book, title: "Dune", status: .planned), MediaItem(kind: .book, title: "Emma", status: .finished)])
        #expect(ChatPrompt.filtered(r, library: lib).count == 3 && lib.bucketList.count == 3)
        let p = ChatPrompt.build(library: lib, messages: [])
        #expect(p.contains("- The Odyssey | Finished | BUCKET LIST (vrea din nou) | nota 10/10") && p.contains("- Undertale | Dropped | BUCKET LIST (vrea din nou)")
            && p.contains("- Dune | Planned | BUCKET LIST\n") && p.contains("- Emma | Finished\n"))
    }
    @Test func argumentsAreLockedDown() {
        let a = ClaudeRunner.arguments(system: "s", web: true, effort: "medium")
        #expect(a[a.firstIndex(of: "--tools")! + 1] == "WebSearch" && a.contains("--strict-mcp-config") && a[a.firstIndex(of: "--setting-sources")! + 1] == "")
    }
    @Test func unknownKindKeepsConversation() throws {
        let j = #"[{"id":"6C1B2A5E-0000-4000-8000-000000000001","updatedAt":"2026-12-23T19:00:00Z","messages":[{"role":"assistant","text":"Ia","recommendations":[{"title":"P","kind":"podcast","why":""},{"title":"Dune","kind":"movie","why":""}]}]}]"#
        let c = try LibraryStore.decoder.decode([Conversation].self, from: Data(j.utf8))
        #expect(c[0].messages[0].text == "Ia" && c[0].messages[0].recommendations.map(\.title) == ["Dune"])
        #expect(ChatPrompt.recommendations("```recomandari\n[{\"title\":\"P\",\"kind\":\"podcast\",\"why\":\"\"}]\n```").isEmpty)
    }
    @Test func missingBinary() async {
        let r = ClaudeRunner(workdir: URL.temporaryDirectory, binary: nil)
        await #expect(throws: ChatError.notInstalled) { for try await _ in r.run(system: "", prompt: "") {} }
    }
    @Test func proposals() {
        let items = [MediaItem(kind: .movie, title: "Shawshenk Redemtion", status: .finished, rating: 10, years: [2026]), MediaItem(kind: .anime, title: "JJK")]
        let p = Proposal.parse("```json\n[{\"i\":0,\"title\":\"The Shawshank Redemption\",\"year\":1994,\"genres\":[\"Drama\"]},{\"i\":9,\"title\":\"x\"}]\n```", items: items)
        #expect(p.count == 1)
        var i = items[0]; p[0].apply(to: &i)
        #expect(i.title == "The Shawshank Redemption" && i.rating == 10 && i.status == .finished && i.releaseYear == 1994 && i.genres == ["Drama"])
        #expect(Proposal(id: UUID(), title: "Jujutsu Kaisen — Season 3", year: nil, genres: []).query(kind: .anime, creator: "") == "Jujutsu Kaisen Season 3")
    }
}
