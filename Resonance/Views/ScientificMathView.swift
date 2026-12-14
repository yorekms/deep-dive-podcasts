import SwiftUI

// MARK: - Native SwiftUI Scientific Math Typesetter (Zero WebView, True Sub/Superscript Baseline Offsets)

enum ScientificMathFormatter {
    struct ParsedStep {
        let heading: String?
        let body: String
        let equations: [String]
    }

    // Pre-compiled regexes (compiled once for zero scrolling/rendering overhead)
    private static let reMultNum = try? NSRegularExpression(pattern: #"(\d)\s*\*\s*(\d)"#)
    private static let reSciX = try? NSRegularExpression(pattern: #"(\d(?:\.\d+)?)\s+[xX]\s+(10\b|\d)"#)
    private static let reAlgDot = try? NSRegularExpression(pattern: #"(?<=[A-Za-z0-9\)\]Α-ω])\s*\*\s*(?=[A-Za-z0-9\(\[Α-ω])"#)
    private static let reDeltaDelta = try? NSRegularExpression(pattern: #"\bDelta_Delta_([A-Za-z])"#)
    private static let reDeltaUnderscore = try? NSRegularExpression(pattern: #"\bDelta_([A-Za-z])"#)
    private static let reDeltaGlued = try? NSRegularExpression(pattern: #"\bDelta([EGHPSVTxpL])\b"#)
    private static let reDeltaSpaced = try? NSRegularExpression(pattern: #"\bDelta\s+([A-Za-z])"#)
    private static let reLogBase = try? NSRegularExpression(pattern: #"\blog(10|2)\b"#)
    private static let reSqrt = try? NSRegularExpression(pattern: #"\bsqrt\s*\("#)
    private static let reSumOp = try? NSRegularExpression(pattern: #"(?<=[\(\[=≈~\+\-−\s])sum(?=\s+[A-Za-zα-ωΔ\(\[])"#)
    private static let reFiveSigma = try? NSRegularExpression(pattern: #"(\d+)-sigma\b"#)
    private static let reUnitMu = try? NSRegularExpression(pattern: #"\bu(M|L|g|m|s|A|V|mol|W|Hz|Pa)\b"#)
    private static let reAngstrom = try? NSRegularExpression(pattern: #"\bAngstroms?\b"#)
    private static let reUnaryMinus = try? NSRegularExpression(pattern: #"(?<=[\(\[\^=≈~,\s])-(?=[0-9A-Za-zΑ-ω∑√\(\[])"#)
    private static let reEquationClause = try? NSRegularExpression(
        pattern: #"(?:^|[;:\(\s])([A-Za-zΔα-ω\[][A-Za-z0-9_Δα-ω\^\(\)\[\]\*\/]{0,24}\s*(?:=|≈|~)\s*[^.;\n]{3,92})"#
    )

    private static let greekRules: [(NSRegularExpression?, String)] = {
        let pairs: [(String, String)] = [
            ("alpha", "α"), ("beta", "β"), ("gamma", "γ"), ("delta", "δ"),
            ("epsilon", "ε"), ("zeta", "ζ"), ("eta", "η"), ("theta", "θ"),
            ("kappa", "κ"), ("lambda", "λ"), ("mu", "μ"), ("nu", "ν"),
            ("xi", "ξ"), ("pi", "π"), ("rho", "ρ"), ("sigma", "σ"),
            ("tau", "τ"), ("phi", "φ"), ("chi", "χ"), ("psi", "ψ"),
            ("omega", "ω"), ("Gamma", "Γ"), ("Lambda", "Λ"), ("Sigma", "Σ"),
            ("Omega", "Ω"), ("Phi", "Φ"), ("Psi", "Ψ"), ("Theta", "Θ")
        ]
        // Only replace Greek words in genuine mathematical context (adjacent to operator, paren, caret, underscore, equals, or function call)
        // so normal English/clinical phrases like "Nile delta", "beta cell", or "Abeta/tau" stay natural.
        return pairs.map { word, sym in
            let strictPat = #"(?:(?<=[\(\[\^_\-\+−·×÷/=≈~])\b"# + word + #"\b|(?<=[·×÷/]\s)\b"# + word + #"\b(?=[,\s\)\]])|\b"# + word + #"\b(?=[\^_=≈~·×÷/\*]|[\s]*[=≈~·×÷/\*]|\([A-Za-z0-9\s,\|\-\+−]+\))|\(\s*\b"# + word + #"\b\s*\))"#
            return (try? NSRegularExpression(pattern: strictPat), sym)
        }
    }()

    /// Splits a raw calculation step into optional heading, body, and extracted standout equations.
    static func parseStep(_ raw: String) -> ParsedStep {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var heading: String? = nil
        var body = trimmed

        if let colonRange = trimmed.range(of: ": ") {
            let prefix = String(trimmed[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = String(trimmed[colonRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.count >= 6 && prefix.count <= 145 && !rest.isEmpty {
                heading = prefix
                body = rest
            }
        }

        let equations = extractStandoutEquations(from: body)
        return ParsedStep(heading: heading, body: body, equations: equations)
    }

    /// Extracts up to 2 crisp, self-contained equation expressions from a step body to highlight in serif callout boxes.
    private static func extractStandoutEquations(from text: String) -> [String] {
        guard let re = reEquationClause else { return [] }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var results: [String] = []
        var seen = Set<String>()

        for m in matches where m.numberOfRanges > 1 {
            var candidate = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)

            // Trim trailing prose clauses (", where ...", " with ...", " because ...", " gives ...", " per ...")
            for stopper in [", where ", ", with ", ", which ", ", giving ", ", yielding ", ", leaving ", " where ", " because ", " so ", " — ", " – "] {
                if let r = candidate.range(of: stopper, options: .caseInsensitive) {
                    candidate = String(candidate[..<r.lowerBound])
                }
            }
            candidate = balanceTrailingDelimiters(candidate).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:!"))

            // Keep only genuine formulas (must contain an operator, function, sub/superscript, or scientific notation beyond a trivial "N = 19")
            guard candidate.count >= 8 && candidate.count <= 105 else { continue }
            let looksFormula = candidate.contains("_")
                || candidate.contains("^")
                || candidate.contains("*")
                || candidate.contains("×")
                || candidate.contains("·")
                || candidate.contains("/")
                || candidate.contains("÷")
                || candidate.contains("sqrt")
                || candidate.contains("exp(")
                || candidate.contains("ln(")
                || candidate.contains("log")
                || candidate.contains("Delta")
                || candidate.contains("Δ")
                || candidate.range(of: #"[=≈].*[=≈]"#, options: .regularExpression) != nil
            guard looksFormula else { continue }

            // Avoid prose fragments that have too many plain lowercase English words in a row
            let englishWordRuns = candidate.range(of: #"\b[a-z]{4,}\s+[a-z]{4,}\s+[a-z]{4,}\b"#, options: .regularExpression) != nil
            guard !englishWordRuns else { continue }

            let key = candidate.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                results.append(candidate)
                if results.count >= 2 { break }
            }
        }
        return results
    }

    private static func balanceTrailingDelimiters(_ s: String) -> String {
        var str = s
        var openParen = 0
        var openBracket = 0
        for ch in str {
            if ch == "(" { openParen += 1 }
            else if ch == ")" { openParen -= 1 }
            else if ch == "[" { openBracket += 1 }
            else if ch == "]" { openBracket -= 1 }
        }
        while openParen < 0, str.hasSuffix(")") {
            str.removeLast()
            openParen += 1
        }
        while openBracket < 0, str.hasSuffix("]") {
            str.removeLast()
            openBracket += 1
        }
        while openParen > 0, let idx = str.lastIndex(of: "(") {
            str = String(str[..<idx])
            openParen -= 1
        }
        return str
    }

    /// Converts ASCII mathematical notation into rich Unicode symbols while preserving normal English prose.
    static func normalizeSymbols(_ raw: String) -> String {
        var s = raw
        // Direct multi-character math operators
        s = s.replacingOccurrences(of: "<=>", with: "⇔")
        s = s.replacingOccurrences(of: "->", with: "→")
        s = s.replacingOccurrences(of: "<-", with: "←")
        s = s.replacingOccurrences(of: ">=", with: "≥")
        s = s.replacingOccurrences(of: "<=", with: "≤")
        s = s.replacingOccurrences(of: "!=", with: "≠")
        s = s.replacingOccurrences(of: "~=", with: "≈")
        s = s.replacingOccurrences(of: "+/-", with: "±")
        s = s.replacingOccurrences(of: "downarrow_", with: "↓")
        s = s.replacingOccurrences(of: "downarrow", with: "↓")
        s = s.replacingOccurrences(of: "uparrow", with: "↑")

        s = apply(reDeltaDelta, to: s, template: "ΔΔ$1")
        s = apply(reDeltaUnderscore, to: s, template: "Δ$1")
        s = apply(reDeltaGlued, to: s, template: "Δ$1")
        s = apply(reDeltaSpaced, to: s, template: "Δ$1")
        s = apply(reSciX, to: s, template: "$1 × $2")
        s = apply(reMultNum, to: s, template: "$1 × $2")
        s = apply(reAlgDot, to: s, template: " · ")
        s = apply(reSqrt, to: s, template: "√(")
        s = apply(reLogBase, to: s, template: "log_$1")
        s = apply(reSumOp, to: s, template: "∑")
        s = apply(reFiveSigma, to: s, template: "$1σ")
        s = apply(reUnitMu, to: s, template: "μ$1")
        s = apply(reAngstrom, to: s, template: "Å")

        for (re, sym) in greekRules {
            guard let re else { continue }
            let ns = s as NSString
            let matches = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
            if matches.isEmpty { continue }
            var mutable = s
            for m in matches.reversed() {
                let sub = (mutable as NSString).substring(with: m.range)
                let replaced: String
                if sub.hasPrefix("(") && sub.hasSuffix(")") {
                    replaced = "(\(sym))"
                } else {
                    replaced = sym
                }
                if let swiftRange = Range(m.range, in: mutable) {
                    mutable.replaceSubrange(swiftRange, with: replaced)
                }
            }
            s = mutable
        }

        s = apply(reUnaryMinus, to: s, template: "−")
        return s
    }

    private static func apply(_ re: NSRegularExpression?, to text: String, template: String) -> String {
        guard let re else { return text }
        let ns = text as NSString
        return re.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    /// Builds a native SwiftUI `AttributedString` with true raised superscripts and lowered subscripts via `baselineOffset`.
    static func attributedMath(
        _ raw: String,
        baseSize: CGFloat = 13.5,
        baseWeight: Font.Weight = .regular,
        baseDesign: Font.Design = .default,
        baseColor: Color = Color(white: 0.90),
        accentColor: Color = ResonancePalette.cyan,
        isEquationBox: Bool = false
    ) -> AttributedString {
        let normalized = normalizeSymbols(raw)
        let chars = Array(normalized)
        let count = chars.count
        var result = AttributedString()
        var buffer = ""
        var i = 0

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            var chunk = AttributedString(buffer)
            chunk.font = .system(size: baseSize, weight: baseWeight, design: baseDesign)
            chunk.foregroundColor = baseColor
            result.append(chunk)
            buffer = ""
        }

        func appendScript(_ text: String, isSuper: Bool) {
            guard !text.isEmpty else { return }
            var chunk = AttributedString(text)
            chunk.font = .system(
                size: max(9.5, baseSize * 0.72),
                weight: isSuper ? .semibold : .medium,
                design: isEquationBox ? .serif : baseDesign
            )
            chunk.baselineOffset = isSuper ? (baseSize * 0.34) : (-baseSize * 0.24)
            chunk.foregroundColor = isEquationBox ? accentColor : baseColor
            result.append(chunk)
        }

        while i < count {
            let ch = chars[i]

            // Handle Superscript (`^`)
            if ch == "^", i + 1 < count, i > 0, isValidScriptBase(chars[i - 1]) {
                let (token, nextIndex) = consumeScriptToken(chars: chars, start: i + 1, isSuper: true)
                if !token.isEmpty {
                    flushBuffer()
                    appendScript(token, isSuper: true)
                    i = nextIndex
                    continue
                }
            }

            // Handle Subscript (`_`)
            if ch == "_", i + 1 < count, i > 0, isValidSubscriptContext(chars: chars, underscoreIndex: i) {
                let (token, nextIndex) = consumeScriptToken(chars: chars, start: i + 1, isSuper: false)
                if !token.isEmpty {
                    flushBuffer()
                    appendScript(token, isSuper: false)
                    i = nextIndex
                    continue
                }
            }

            buffer.append(ch)
            i += 1
        }
        flushBuffer()
        return result
    }

    private static func isValidScriptBase(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == ")" || ch == "]" || ch == "}" || ch == "°"
    }

    private static func isValidSubscriptContext(chars: [Character], underscoreIndex: Int) -> Bool {
        let prev = chars[underscoreIndex - 1]
        guard prev.isLetter || prev == ")" || prev == "]" else { return false }

        // Avoid turning registry/ID prefixes like TRL_181, NCT_04, PDB_8HUO, or HGVS mutation strings (A775_G776) into subscripts
        var wordStart = underscoreIndex - 1
        while wordStart > 0 && (chars[wordStart - 1].isLetter || chars[wordStart - 1].isNumber) {
            wordStart -= 1
        }
        let prefix = String(chars[wordStart..<underscoreIndex])
        if ["TRL", "NCT", "PDB", "PMID", "PMC", "HTTP", "HTTPS", "URL"].contains(prefix.uppercased()) {
            return false
        }
        if prefix.last?.isNumber == true && prefix.count >= 3 {
            return false
        }
        return true
    }

    private static func consumeScriptToken(chars: [Character], start: Int, isSuper: Bool) -> (String, Int) {
        let count = chars.count
        guard start < count else { return ("", start) }

        // Parenthesized or braced group: e.g. `10^(-8)`, `e^(-β · ΔE)`, `^(1/2)`, `_{obs}`
        if chars[start] == "(" || chars[start] == "{" {
            let openCh = chars[start]
            let closeCh: Character = (openCh == "(") ? ")" : "}"
            var depth = 0
            var j = start
            while j < count {
                if chars[j] == openCh { depth += 1 }
                else if chars[j] == closeCh {
                    depth -= 1
                    if depth == 0 {
                        let inner = String(chars[(start + 1)..<j])
                        if inner.count <= 28 {
                            return (inner, j + 1)
                        }
                        return ("", start)
                    }
                }
                j += 1
            }
        }

        // Bare token: e.g. `10^7`, `10^-8`, `p_slip`, `p_0`, `k_B`, `chi^2_obs`
        var j = start
        if isSuper && (chars[j] == "+" || chars[j] == "-" || chars[j] == "−") {
            j += 1
        }
        while j < count {
            let c = chars[j]
            if c.isLetter || c.isNumber || c == "." || c == "*" || (isSuper && (c == "/" || c == "−" || c == "+")) {
                j += 1
            } else if !isSuper && c == "_" && j + 1 < count && (chars[j + 1].isLetter || chars[j + 1].isNumber) {
                // Allow compact multi-part subscripts like `DeltaG_DNA_melt` -> subscript `DNA,melt`
                j += 1
            } else {
                break
            }
            if j - start > 18 { break }
        }
        var rawToken = String(chars[start..<j])
        while rawToken.hasSuffix(".") || rawToken.hasSuffix("_") {
            rawToken.removeLast()
            j -= 1
        }
        if !isSuper {
            rawToken = rawToken.replacingOccurrences(of: "_", with: "·")
        }
        return (rawToken, j)
    }
}

// MARK: - Rich Worked Calculation Card (Heading + Serif Equation Callouts + Typeset Steps + Audio Jump)

struct WorkedCalculationCard: View {
    let calculation: WorkedCalculation
    let knownPdbs: [PdbStructure]
    let onJumpToTimestamp: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Card Header + 1-Tap Audio Timestamp Jump
            HStack(alignment: .top, spacing: 8) {
                Text(
                    ScientificMathFormatter.attributedMath(
                        calculation.title,
                        baseSize: 13.5,
                        baseWeight: .bold,
                        baseDesign: .default,
                        baseColor: .white,
                        accentColor: ResonancePalette.cyan
                    )
                )
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                if let sec = calculation.timestampSec {
                    Button {
                        Haptics.light()
                        onJumpToTimestamp(sec)
                    } label: {
                        Label(
                            calculation.timestampLabel ?? TimeFormatter.clock(sec),
                            systemImage: "play.fill"
                        )
                        .font(.caption2.monospacedDigit().weight(.heavy))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(ResonancePalette.purple.opacity(0.22))
                        .foregroundStyle(ResonancePalette.purple)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Numbered Derivation Steps
            ForEach(Array(calculation.steps.enumerated()), id: \.offset) { idx, rawStep in
                let parsed = ScientificMathFormatter.parseStep(rawStep)

                VStack(alignment: .leading, spacing: 7) {
                    // Step Number + Optional Heading
                    if let heading = parsed.heading {
                        HStack(alignment: .top, spacing: 7) {
                            Text("\(idx + 1)")
                                .font(.caption2.monospacedDigit().weight(.black))
                                .foregroundStyle(.black)
                                .frame(width: 19, height: 19)
                                .background(ResonancePalette.purple)
                                .clipShape(Circle())
                                .padding(.top, 1)

                            Text(
                                ScientificMathFormatter.attributedMath(
                                    heading,
                                    baseSize: 13,
                                    baseWeight: .bold,
                                    baseColor: .white,
                                    accentColor: ResonancePalette.cyan
                                )
                            )
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    // Highlighted Serif Equation Callout Box(es) — wraps cleanly on phone screens with zero horizontal swiping
                    if !parsed.equations.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(parsed.equations, id: \.self) { eq in
                                Text(
                                    ScientificMathFormatter.attributedMath(
                                        eq,
                                        baseSize: 14.5,
                                        baseWeight: .medium,
                                        baseDesign: .serif,
                                        baseColor: .white,
                                        accentColor: ResonancePalette.cyan,
                                        isEquationBox: true
                                    )
                                )
                                .lineSpacing(4)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 14)
                                .padding(.trailing, 11)
                                .padding(.vertical, 9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(ResonancePalette.cardElevated.opacity(0.9))
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(ResonancePalette.purple)
                                        .frame(width: 3)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(ResonancePalette.purple.opacity(0.28), lineWidth: 1)
                                )
                            }
                        }
                        .padding(.leading, parsed.heading != nil ? 26 : 0)
                    }

                    // Typeset Step Body Prose
                    HStack(alignment: .top, spacing: 7) {
                        if parsed.heading == nil {
                            Text("\(idx + 1)")
                                .font(.caption2.monospacedDigit().weight(.black))
                                .foregroundStyle(.black)
                                .frame(width: 19, height: 19)
                                .background(ResonancePalette.purple)
                                .clipShape(Circle())
                                .padding(.top, 1)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(
                                ScientificMathFormatter.attributedMath(
                                    parsed.body,
                                    baseSize: 13,
                                    baseWeight: .regular,
                                    baseColor: Color(white: 0.88),
                                    accentColor: ResonancePalette.cyan
                                )
                            )
                            .fixedSize(horizontal: false, vertical: true)

                            // Preserve clickable NCT / PDB / PMID chips when referenced inside derivation steps
                            ScientificCitationChipsOnly(text: rawStep, knownPdbs: knownPdbs)
                        }
                        .padding(.leading, parsed.heading != nil ? 26 : 0)
                    }
                }
                .padding(.vertical, 4)

                if idx < calculation.steps.count - 1 {
                    Divider().overlay(Color.white.opacity(0.06))
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ResonancePalette.background)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(ResonancePalette.purple.opacity(0.22), lineWidth: 1)
        )
    }
}

/// Renders ONLY the auto-extracted clickable NCT / PDB / PMID / PMC pills beneath a typeset math block.
struct ScientificCitationChipsOnly: View {
    let text: String
    var knownPdbs: [PdbStructure] = []

    private static let reNCT = try? NSRegularExpression(pattern: #"\bNCT\d{8}\b"#, options: [.caseInsensitive])
    private static let rePDB = try? NSRegularExpression(pattern: #"\bPDB\s*[:#=-]?\s*([1-9][A-Za-z0-9]{3})\b"#, options: [.caseInsensitive])
    private static let rePMID = try? NSRegularExpression(pattern: #"\bPMID[:\s]+(\d{5,9})\b"#, options: [.caseInsensitive])
    private static let rePMC = try? NSRegularExpression(pattern: #"\bPMC\d{5,9}\b"#, options: [.caseInsensitive])

    private struct Chip: Identifiable, Hashable {
        var id: String { "\(label)|\(url.absoluteString)" }
        let label: String
        let url: URL
        let color: Color
    }

    private var chips: [Chip] {
        var results: [Chip] = []
        var seen = Set<String>()
        func add(_ label: String, _ urlStr: String, _ color: Color) {
            guard !seen.contains(label), let u = URL(string: urlStr) else { return }
            seen.insert(label)
            results.append(Chip(label: label, url: u, color: color))
        }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        if let re = Self.reNCT {
            for m in re.matches(in: text, range: full) {
                let code = ns.substring(with: m.range).uppercased()
                add("\(code) ↗", "https://clinicaltrials.gov/study/\(code)", ResonancePalette.emerald)
            }
        }
        if let re = Self.rePDB {
            for m in re.matches(in: text, range: full) where m.numberOfRanges > 1 {
                let pdb = ns.substring(with: m.range(at: 1)).uppercased()
                add("🧬 PDB \(pdb)", "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(pdb)", ResonancePalette.cyan)
            }
        }
        for p in knownPdbs where !p.id.isEmpty && text.localizedCaseInsensitiveContains(p.id) {
            add("🧬 PDB \(p.id)", "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(p.id)", ResonancePalette.cyan)
        }
        if let re = Self.rePMID {
            for m in re.matches(in: text, range: full) where m.numberOfRanges > 1 {
                let pmid = ns.substring(with: m.range(at: 1))
                add("PMID \(pmid) ↗", "https://pubmed.ncbi.nlm.nih.gov/\(pmid)/", ResonancePalette.amber)
            }
        }
        if let re = Self.rePMC {
            for m in re.matches(in: text, range: full) {
                let pmc = ns.substring(with: m.range).uppercased()
                add("\(pmc) ↗", "https://pmc.ncbi.nlm.nih.gov/articles/\(pmc)/", ResonancePalette.emerald)
            }
        }
        return results
    }

    var body: some View {
        let items = chips
        if !items.isEmpty {
            FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(items) { item in
                    Link(destination: item.url) {
                        Text(item.label)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(item.color.opacity(0.18))
                            .foregroundStyle(item.color)
                            .clipShape(Capsule())
                    }
                }
            }
        }
    }
}
