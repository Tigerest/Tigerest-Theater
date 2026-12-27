import Foundation
import Testing
@testable import AppleCore

@Test func aPlainAddressSentToHttpsOfItsHostIsFollowed() throws {
    let asked = URL(string: "http://emby.example.com/System/Info/Public")!
    #expect(try ServerCheck.secured(asked: asked, location: "https://emby.example.com/System/Info/Public").baseURL.absoluteString == "https://emby.example.com/")
    #expect(try ServerCheck.secured(asked: URL(string: "http://Example.com:8096/jellyfin/System/Info/Public")!, location: "https://example.com:8920/jellyfin/system/info/public?x=1").baseURL.absoluteString == "https://example.com:8920/jellyfin/")
}
@Test(arguments: ["https://other.example.com/System/Info/Public", "http://emby.example.com/web/", "/web/index.html", "", "https://user:secret@emby.example.com/System/Info/Public"])
func otherRedirectsAreNotFollowed(_ location: String) {
    let asked = URL(string: "http://emby.example.com/System/Info/Public")!
    #expect(throws: (any Error).self) { try ServerCheck.secured(asked: asked, location: location) }
}
@Test func aRedirectThatLosesThePathSaysHttps() {
    let asked = URL(string: "http://emby.example.com/System/Info/Public")!
    #expect(throws: ServerCheck.Problem("这个服务器要用 https:// 开头的地址")) { try ServerCheck.secured(asked: asked, location: "https://emby.example.com/") }
    #expect(throws: ServerCheck.Problem("这个地址会转到别处，请填写服务器自己的地址")) { try ServerCheck.secured(asked: URL(string: "https://emby.example.com/System/Info/Public")!, location: "https://emby.example.com/login") }
}
@Test func anAnswerThatIsNoServerIsNamed() throws {
    try ServerCheck.identify(status: 200, body: Data(#"{"Id":"a","Version":"4.9"}"#.utf8))
    try ServerCheck.identify(status: 200, body: Data(#"{"Version":"10.11"}"#.utf8))
    for (status, word) in [(200, "没有 Emby"), (404, "404"), (401, "不允许"), (502, "暂时出错"), (418, "418")] {
        let error = #expect(throws: ServerCheck.Problem.self) { try ServerCheck.identify(status: status, body: Data("<html>".utf8)) }
        #expect(error?.text.contains(word) == true)
    }
    #expect(ServerCheck.words(URLError(.serverCertificateUntrusted)).contains("证书"))
    #expect(ServerCheck.words(URLError(.timedOut)).contains("无法连接服务器"))
}
