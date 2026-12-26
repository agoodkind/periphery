/// A preview of a coming major version, turned on by `preview` (`--preview`): the defaults of that version apply to
/// the settings the user does not give.
public enum PreviewVersion: String, CaseIterable, Codable, Equatable, Sendable {
    case v4 = "4.0"
}
