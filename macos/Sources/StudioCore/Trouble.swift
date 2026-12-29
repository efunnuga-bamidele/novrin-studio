import Foundation

/// What went wrong, in words for the user.
public enum Trouble: Error, Equatable, Sendable {
    case damaged(String)
    case missing
    /// The file is no longer the one that was opened.
    case changed
    /// Something else has the name.
    case taken
    case refused(String)

    public var text: String {
        switch self {
        case .damaged(let why): "It is damaged. \(why)"
        case .missing: "It is not there any more."
        case .changed: "The file was changed since it was opened. Take it out and open it again."
        case .taken: "Something else has this name."
        case .refused(let why): why
        }
    }
    public static func text(_ e: any Error) -> String { (e as? Trouble)?.text ?? (e is CancellationError ? "Stopped." : e.localizedDescription) }
}

public enum Limits {
    public static let fileBytes = 200 << 20
    /// Of a picture and of a result.
    public static let dots = 200_000_000
    public static let side = 30_000
    public static let pictures = 2_000
    public static let strokes = 2_000
    public static let strokePoints = 5_000
    public static let recipes = 500
    public static let text = 200
    public static let listBytes = 60 << 20
}
