public extension String {
    /// The Levenshtein distance to another string, counted in characters.
    func editDistance(to other: String) -> Int {
        let lhs = Array(self)
        let rhs = Array(other)
        var previous = Array(0 ... rhs.count)

        for (i, l) in lhs.enumerated() {
            var current = [i + 1]

            for (j, r) in rhs.enumerated() {
                current.append(Swift.min(previous[j + 1] + 1, current[j] + 1, previous[j] + (l == r ? 0 : 1)))
            }

            previous = current
        }

        return previous[rhs.count]
    }
}
