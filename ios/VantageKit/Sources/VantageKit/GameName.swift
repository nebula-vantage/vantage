import Foundation

/// Readable names for games, matching the web app (`pipeline/vantage/game_names.py` and
/// docs/app-experience.md, "Game names").
///
/// Phones and cameras name videos by counter or timestamp (IMG_4021.MOV, PXL_20261128_181502.mp4),
/// which says nothing about the game, so those read "<Weekday> <time of day> game": from the time
/// in the file name when it has one, else from when the game was analyzed. Any other file name is
/// kept as the person wrote it, with underscores (and dashes, when there are no spaces) read as
/// spaces.
public enum GameName {
    public static let maxLength = 120

    /// - Parameter recordedAt: when the video was recorded, from its metadata; a device name
    ///   without a time in it is named from this rather than from `analyzedAt`.
    public static func make(fileName: String, analyzedAt: Date, recordedAt: Date? = nil,
                            calendar: Calendar = .current) -> String {
        let base = fileName.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        var stem = base
        if let dot = base.lastIndex(of: "."), base.drop(while: { $0 == "." }).contains(".") {
            stem = String(base[..<dot])
        }
        stem = stem.trimmingCharacters(in: .whitespaces)
        if stem.isEmpty || isDeviceName(stem) {
            return timeName(fileNameTimestamp(stem, calendar: calendar) ?? recordedAt ?? analyzedAt, calendar: calendar)
        }
        var words = stem.replacingOccurrences(of: "_", with: " ")
        if !words.trimmingCharacters(in: .whitespaces).contains(" ") {
            words = words.replacingOccurrences(of: "-", with: " ")
        }
        var name = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = name.first else { return timeName(analyzedAt, calendar: calendar) }
        if name == name.lowercased() {
            name = first.uppercased() + name.dropFirst()
        }
        return String(name.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    /// "morning" (5–11), "afternoon" (12–16), "evening" (17–20) or "night".
    public static func partOfDay(hour: Int) -> String {
        switch hour {
        case 5..<12: return "morning"
        case 12..<17: return "afternoon"
        case 17..<21: return "evening"
        default: return "night"
        }
    }

    /// "Saturday evening game".
    public static func timeName(_ date: Date, calendar: Calendar = .current) -> String {
        let weekday = calendar.component(.weekday, from: date)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let day = formatter.weekdaySymbols[weekday - 1]
        return "\(day) \(partOfDay(hour: calendar.component(.hour, from: date))) game"
    }

    // Counter, timestamp and export names that cameras, phones and screen recorders give videos.
    private static let devicePatterns = [
        #"^(?:img|vid|mvi|mov|dsc[fn]?|dji|gopr|g[hlx]|pxl|mah|video|clip)[ _-]?e?\d"#,  // IMG_4021, GX010123
        #"^trim\."#,  // iOS trimmed export: trim.4B2A…
        #"^rpreplay"#,  // iOS screen recording
        #"^screen[ _-]?recording"#,  // macOS/iOS screen recording
        #"^[\d\s._-]+$"#,  // 20261128_181502, 1700000000
        #"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-"#,  // UUID (AirDrop, Photos exports)
    ]

    static func isDeviceName(_ stem: String) -> Bool {
        devicePatterns.contains { stem.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// YYYYMMDD then HHMMSS, as in PXL_20261128_181502123, VID_20261128_181502 or 20261128_181502.
    static func fileNameTimestamp(_ stem: String, calendar: Calendar) -> Date? {
        guard let range = stem.range(of: #"20\d{6}[ _T-]?\d{6}"#, options: .regularExpression) else { return nil }
        let digits = stem[range].filter(\.isNumber).map { Int(String($0))! }
        func number(_ start: Int, _ count: Int) -> Int { digits[start..<start + count].reduce(0) { $0 * 10 + $1 } }
        var parts = DateComponents()
        parts.year = number(0, 4)
        parts.month = number(4, 2)
        parts.day = number(6, 2)
        parts.hour = number(8, 2)
        parts.minute = number(10, 2)
        parts.second = number(12, 2)
        guard parts.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: parts)
    }

    /// The local time in a QuickTime creation date ("2026-11-28T10:15:00-0800", what an iPhone
    /// stores), as that same clock time in `timeZone`, ignoring the offset, as the web reads it:
    /// a game recorded at 10:15 in Vancouver is a morning game wherever the phone is now. Nil when
    /// the text doesn't start with such a date.
    public static func recordedWallClock(_ text: String, in timeZone: TimeZone = .current) -> Date? {
        guard text.count >= 19 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: String(text.prefix(19)))
    }
}
