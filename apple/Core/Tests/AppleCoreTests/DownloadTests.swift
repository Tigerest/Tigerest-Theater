import Foundation
import Testing
@testable import AppleCore
@Test func rangeResponsesNeverSilentlyCorruptFiles() {
    #expect(ResumePolicy.decide(status:206,headers:["content-range":"bytes 100-199/200","etag":"a"],received:100,validator:"a") == .append)
    #expect(ResumePolicy.decide(status:200,headers:[:],received:100,validator:nil) == .restart)
    #expect(ResumePolicy.decide(status:206,headers:["content-range":"bytes 90-199/200"],received:100,validator:nil) == .reject)
    #expect(ResumePolicy.decide(status:206,headers:["content-range":"bytes 100-199/200","etag":"b"],received:100,validator:"a") == .restart)
    #expect(ResumePolicy.decide(status:416,headers:["content-range":"bytes */200","etag":"a"],received:200,validator:"a") == .complete)
    #expect(ResumePolicy.decide(status:416,headers:["content-range":"bytes */200"],received:100,validator:nil) == .reject)
    #expect(ResumePolicy.decide(status:500,headers:[:],received:0,validator:nil) == .reject)
}
@Test func staleOfflinePlaybackCannotOverwriteNewerServerProgress() {
    let progress=OfflineProgress(position:50,recordedAt:Date(timeIntervalSince1970:100))
    #expect(!progress.mayUpload(serverUpdatedAt:Date(timeIntervalSince1970:101)))
    #expect(progress.mayUpload(serverUpdatedAt:Date(timeIntervalSince1970:99)))
}
@Test func downloadsBelongToTheViewerWhateverAddressTheServerIsReachedAt() {
    let user = "0123456789abcdef0123456789abcdef", other = "fedcba9876543210fedcba9876543210"
    let http = "http://films.example:8096", https = "https://films.example", home = "http://192.168.1.5:8096/emby", path = "/Items/1/Download?api_key=a/b"
    func record(_ id: String, _ address: String, _ user: String) -> DownloadRecord {
        DownloadRecord(id: id, owner: DownloadOwners.name(address: address, user: user), itemID: "", title: id, fileName: id + ".mkv")
    }
    let records = [record("old", http, user), record("home", home, user), record("imported", http, user), record("theirs", http, other),
                   DownloadRecord(id: "signed out", owner: "", itemID: "", title: "", fileName: "")]
    let source = ["old": http + "/emby" + path, "home": home + path, "theirs": http + "/emby" + path]
    func listed(_ owners: DownloadOwners) -> [String] { records.filter { owners.all.contains($0.owner) }.map(\.id) }
    func signedIn(_ owners: DownloadOwners, _ address: String, _ user: String) -> DownloadOwners {
        var next = owners; next.signIn(address: address, user: user, records: records) { source[$0.id] }; return next
    }
    // Kept by 3.4.0: one name. The list is as it was before anyone signs in.
    let before = DownloadOwners(stored: DownloadOwners.name(address: http, user: user))
    #expect(listed(before) == ["old", "imported"])
    let moved = signedIn(before, https, user)
    #expect(listed(moved) == ["old", "home", "imported"] && moved.current == DownloadOwners.name(address: https, user: user))
    // Started without a network the names are the ones kept, and there and back changes nothing.
    #expect(DownloadOwners(stored: moved.stored) == moved)
    #expect(listed(signedIn(signedIn(moved, home, user), https, user)) == ["old", "home", "imported"])
    #expect(listed(signedIn(moved, https, other)) == ["theirs"])
    let out = signedIn(moved, "", "")
    #expect(listed(out) == ["signed out"] && DownloadOwners(stored: out.stored) == out)
    #expect(listed(signedIn(out, https, user)) == ["old", "home", "imported"])
    // The download goes: what was imported under its name takes over the address, and passes it on in its turn.
    let downloaded = records[0], imported = records[2]
    #expect(DownloadOwners.heir(of: downloaded, in: records) { source[$0.id] }?.id == "imported")
    #expect(DownloadOwners.heir(of: records[3], in: records) { source[$0.id] } == nil && DownloadOwners.heir(of: records[4], in: records) { source[$0.id] } == nil)
    var left = DownloadOwners(stored: ""); left.signIn(address: https, user: user, records: [imported]) { _ in http + "/emby/Items/1/Download" }
    #expect(left.all.contains(imported.owner))
    // Without the address it was downloaded from a record proves nothing.
    var blind = before; blind.signIn(address: https, user: user, records: records) { _ in nil }
    #expect(listed(blind).isEmpty)
}
