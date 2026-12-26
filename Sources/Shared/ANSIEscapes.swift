public extension String {
    /// The string without the ANSI escape sequences that colour terminal output: CSI sequences (`ESC [ … final`),
    /// OSC, DCS, SOS, PM and APC strings (ended by BEL or `ESC \`), and two-character `ESC x` sequences.
    var withoutANSIEscapes: String {
        guard unicodeScalars.contains("\u{1B}") else { return self }

        var result = String.UnicodeScalarView()
        var scalars = unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            guard scalar == "\u{1B}" else {
                result.append(scalar)
                continue
            }
            guard let kind = scalars.next() else { break }

            switch kind {
            case "[":
                while let next = scalars.next(), !(0x40 ... 0x7E).contains(next.value) {}
            case "]", "P", "X", "^", "_":
                var previous: Unicode.Scalar?
                while let next = scalars.next() {
                    if next == "\u{07}" || (previous == "\u{1B}" && next == "\\") {
                        break
                    }
                    previous = next
                }
            default:
                break
            }
        }
        return String(result)
    }
}
