import Foundation
/// What an address says to System/Info/Public, in words a viewer can act on. The same rules as on Android.
public enum ServerCheck {
    public static let who = "System/Info/Public"
    public struct Problem: LocalizedError, Equatable, Sendable {
        public let text: String
        public init(_ text: String) { self.text = text }
        public var errorDescription: String? { text }
    }
    private static let notOne = "这个地址上没有 Emby 或 Jellyfin 服务器"
    /// The https address of the same host a plain address sends to (a reverse proxy does so): its server is
    /// asked there once, and that address is kept. Any other redirect names some other place.
    public static func secured(asked: URL, location: String?) throws -> ServerAddress {
        let target = location.flatMap { URL(string: $0, relativeTo: asked)?.absoluteURL }
        let same = asked.scheme?.lowercased() == "http" && target?.scheme?.lowercased() == "https"
            && target?.host()?.lowercased() == asked.host()?.lowercased()
        guard same, let target else { throw Problem("这个地址会转到别处，请填写服务器自己的地址") }
        guard var parts = URLComponents(url: target, resolvingAgainstBaseURL: false),
              parts.percentEncodedPath.lowercased().hasSuffix("/" + who.lowercased()) else { throw Problem("这个服务器要用 https:// 开头的地址") }
        parts.percentEncodedPath = String(parts.percentEncodedPath.dropLast(who.count)); parts.query = nil; parts.fragment = nil
        return try ServerAddress(parts.string ?? "")
    }
    public static func identify(status: Int, body: Data) throws {
        switch status {
        case 200..<300: break
        case 401, 403: throw Problem("服务器不允许访问（\(status)）")
        case 404: throw Problem(notOne + "（404）")
        case 500..<600: throw Problem("服务器暂时出错（\(status)），请稍后再试")
        default: throw Problem("服务器的回应不对（\(status)）")
        }
        let info = try? JSONDecoder().decode(JSONValue.self, from: body)
        guard info?["Id"].string != nil || info?["Version"].string != nil else { throw Problem(notOne) }
    }
    /// Nothing answered at all. Any answer, a refusal, or a certificate the viewer has to decide about is something else.
    public static func unreachable(_ error: any Error) -> Bool {
        let codes: [URLError.Code] = [.timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff]
        return (error as? URLError).map { codes.contains($0.code) } ?? false
    }
    /// What to say when an address could not be connected to.
    public static func words(_ error: any Error) -> String {
        if let problem = error as? Problem { return problem.text }
        if error is ServerPage { return ServerPage.words }
        switch (error as? URLError)?.code {
        case .appTransportSecurityRequiresSecureConnection?: return "系统拦截了不加密的 HTTP 连接，请改用 https:// 开头的地址。"
        case .secureConnectionFailed?, .serverCertificateUntrusted?, .serverCertificateHasBadDate?, .serverCertificateHasUnknownRoot?, .serverCertificateNotYetValid?:
            return "没有建立安全连接，服务器的证书可能无效。"
        case .notConnectedToInternet?: return "无法连接服务器，这台设备现在没有网络。"
        default: return "无法连接服务器，请检查地址、端口和当前网络后重试。"
        }
    }
}
