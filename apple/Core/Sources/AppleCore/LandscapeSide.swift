/// Which side of a phone is up while it shows video in landscape, from the
/// accelerometer (x points to the right side and y to the top in portrait).
public struct LandscapeSide: Sendable {
    /// Named like the interface orientations: `right` has the charging port on the right.
    public enum Side: Sendable { case left, right }
    private var candidate: Side?
    private var since = 0.0
    public init() {}
    /// The side once the phone has been held that way for a moment. Nil while it
    /// stands upright, lies flat or is being turned: the picture then stays.
    public mutating func sample(x: Double, y: Double, time: Double) -> Side? {
        let side: Side? = abs(x) > 0.5 && abs(x) > abs(y) ? (x < 0 ? .right : .left) : nil
        if side != candidate { candidate = side; since = time }
        return time - since >= 0.3 ? side : nil
    }
}
