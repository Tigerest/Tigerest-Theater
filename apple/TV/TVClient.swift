import AppleCore
import Foundation

/// Self-reported build details for the comment, danmaku and anime services.
/// (A file of its own: the model, the comments and the danmaku host are each tested without the other two.)
enum TVClient {
    static let headers = ClientIdentity.headers(platform: "tvOS", version: AppVersion.current)
}
