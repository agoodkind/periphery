/// The version of a new baseline file. A baseline that is read keeps its version when it is written again: only
/// `periphery baseline migrate` converts a version 1 or 2 baseline to version 3.
public enum BaselineFormat: Int, CaseIterable, Equatable, Sendable {
    /// Entries keyed by the ids of the declarations (their USRs), which hide a result of any rule.
    case v2 = 2
    /// Entries keyed by the result ids (`p2_…`), which include the rule.
    case v3 = 3

    public static let `default` = BaselineFormat.v2
}
