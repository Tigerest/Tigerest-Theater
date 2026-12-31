import Foundation
/// Many a shared server answers its interface only and keeps its web page shut, which the iPhone and iPad app still
/// needs. The same rules and words as on Android and the desktop (ServerPage.kt, native/find-webclient.js).
public enum ServerPage: LocalizedError, Equatable, Sendable {
    /// A page came, with nothing in it.
    case empty
    /// The page of a server just chosen is refused, not there, or the connection is closed without a word.
    case shut
    public static let words = "这台服务器没有开放网页端，暂时打不开。大河影院正在更新这一块，日后会支持。"
    public var errorDescription: String? { Self.words }
    /// For the shared chooser, which has the same words. Chosen once more, the server in use says it on its own card.
    public static func word(chosen: String, inUse: String?) -> String {
        let chosen = ServerHistory.canonicalAddress(chosen.contains("://") ? chosen : "http://" + chosen)
        return chosen != nil && chosen == inUse.flatMap(ServerHistory.canonicalAddress) ? "no-page-here" : "no-page"
    }
    /// Whether there is a page: those of Emby and Jellyfin are made by scripts, and one that only leads on may still get there.
    public static let ask = "Boolean(document.scripts.length || document.querySelector('meta[http-equiv=refresh i], iframe, frame'))"
    /// Only a plain no: a page that is gone by the time it is asked says nothing of its server.
    public static func isEmpty(_ answer: Any?) -> Bool { (answer as? Bool) == false }
    /// What the server says for its page a moment after its interface has answered. Anything else may pass.
    public static func isShut(status: Int) -> Bool { [403, 404, 410].contains(status) }
    /// Closed without a word. WebKit has the same code for a connection that was reset.
    public static func isShut(_ error: any Error) -> Bool { (error as? URLError)?.code == .networkConnectionLost }
}
