import Testing

/// The suites that point `Projects.root` at a folder of their own. It is one place for the whole app, and the automatic project
/// is written in the background, so these run one after another rather than beside each other.
@Suite(.serialized)
enum ProjectsDisk {}
