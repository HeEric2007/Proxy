/// The two sides of the call. Each has its own audio stream, so no voice recognition is needed.
public enum Speaker: String, Codable, Sendable {
    case interviewer
    case candidate
}
