import Foundation

/// Readable names for games, matching the web app (`pipeline/vantage/game_names.py` and
/// docs/app-experience.md, "Game names").
///
/// Phones and cameras name videos by counter or timestamp (IMG_4021.MOV, PXL_20261128_181502.mp4),
/// which says nothing about the game, so those read "<Weekday> <time of day> game": from the time
/// in the file name when it has one, else from when the game was analyzed. So do long names that
/// tools and datasets make, joined by underscores or dashes with a code in them. Any
/// other file name is kept as the person wrote it, with underscores (and dashes, when there are no
/// spaces) read as spaces.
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
        // A saved game's name is read again later (the web app's games list does), so it's read
        // until reading changes nothing: "clip_" shows as "Clip", which reads as a camera's name,
        // and cutting a long name to maxLength can drop the only space that kept its dashes.
        var name = shownName(stem)
        for _ in 0..<maxLength {
            guard let current = name else { break }
            let again = shownName(current)
            if again == current {
                return current
            }
            name = again
        }
        let spaced = stem.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return timeName(fileNameTimestamp(spaced, calendar: calendar) ?? recordedAt ?? analyzedAt, calendar: calendar)
    }

    /// How a name reads once shown, or nil when a camera or a tool made it (the web app's
    /// game_names.py reads names the same way).
    static func shownName(_ text: String) -> String? {
        let stem = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")  // A tab or a run of spaces is one space.
        if readsAsCameraName(stem) {
            return nil
        }
        var words = stem.replacingOccurrences(of: "_", with: " ")
        if !words.trimmingCharacters(in: .whitespaces).contains(" ") {
            words = words.replacingOccurrences(of: "-", with: " ")
        }
        var name = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = name.first else { return nil }
        if name == name.lowercased() {
            name = first.uppercased() + name.dropFirst()
        }
        return String(name.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    /// Whether a name, as written or as shown, is one a camera or a tool made rather than a title.
    /// Separators around it aren't part of it: "clip_" and "_video" are a bare "clip" and "video".
    static func readsAsCameraName(_ text: String) -> Bool {
        let core = text.trimmingCharacters(in: CharacterSet(charactersIn: " _-"))
        return core.isEmpty || isDeviceName(core) || isCodedSlug(core)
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
        #"^c\d{4}$"#,  // Sony camera clip: C0042
        #"^whatsapp[ _-]?video"#,  // WhatsApp Video 2026-11-28 at 18.15.02
        #"^(?:video|movie|clip|untitled)(?:[ _-]?\d+)?$"#,  // a bare "video", "Movie 2"
        #"^trim\."#,  // iOS trimmed export: trim.4B2A…
        #"^rpreplay"#,  // iOS screen recording
        #"^screen[ _-]?recording"#,  // macOS/iOS screen recording
        #"^[\d\s._-]+$"#,  // 20261128_181502, 1700000000
        #"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-"#,  // UUID (AirDrop, Photos exports)
        vantageCamera,  // Vantage's own camera
    ]

    /// What Vantage's camera names a match it records (Record a match on iPhone), by the UTC time
    /// it started and a short code: Match-2026-12-06T231500-4F2A9C.
    private static let vantageCamera = #"^match-20\d\d-\d\d-\d\dt\d{6}-[0-9a-f]{6}"#

    static func isDeviceName(_ stem: String) -> Bool {
        devicePatterns.contains { stem.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// A long name joined by underscores or dashes with a code in it (a four-digit zero-padded
    /// number such as 0500, or a number of nine or more digits) was made by a tool or a dataset,
    /// not typed (indoor_doubles_fwuks_0500_long_mid_baseline read as a title), so it's named by
    /// the day and time, as camera names are. Short counters people type (Game_01, week-03),
    /// years and dates don't count as codes.
    static func isCodedSlug(_ stem: String) -> Bool {
        guard !stem.contains(where: \.isWhitespace) else { return false }
        let parts = stem.split(whereSeparator: { $0 == "_" || $0 == "-" })
        return parts.count >= 4 && parts.contains { part in
            part.range(of: #"^(?:0\d{3}|\d{9,})$"#, options: .regularExpression) != nil
        }
    }

    /// A date then a time, as in PXL_20261128_181502123, VID_20261128_181502, 20261128_181502 or
    /// with separators, as WhatsApp and some cameras write them: 2026-11-28 at 18.15.02.
    /// A 12-hour time ("at 10.05.12 PM", as screen recordings write it) is read as such. Pixel
    /// phones and Vantage's camera name videos by the UTC time, so their time is converted to the
    /// local one.
    static func fileNameTimestamp(_ stem: String, calendar: Calendar) -> Date? {
        let pattern = #"(20\d\d)[-_.]?(\d\d)[-_.]?(\d\d)(?:[ _T-]|\s+at\s+)?(\d{1,2})[.:_-]?(\d\d)[.:_-]?(\d\d)(?:\s*([AaPp])[Mm])?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: stem, range: NSRange(stem.startIndex..., in: stem)) else { return nil }
        func group(_ index: Int) -> String? {
            Range(match.range(at: index), in: stem).map { String(stem[$0]) }
        }
        guard let year = group(1).flatMap(Int.init), let month = group(2).flatMap(Int.init),
              let day = group(3).flatMap(Int.init), var hour = group(4).flatMap(Int.init),
              let minute = group(5).flatMap(Int.init), let second = group(6).flatMap(Int.init) else { return nil }
        if let half = group(7) {  // 12 AM is midnight, 12 PM noon.
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half.lowercased() == "p" ? 12 : 0)
        }
        // File names count years in the Gregorian calendar, whatever calendar the phone uses (a
        // Buddhist or Japanese one would read 2026 as another year).
        var gregorian = Calendar(identifier: .gregorian)
        let utc = stem.lowercased().hasPrefix("pxl_")
            || stem.range(of: vantageCamera, options: [.regularExpression, .caseInsensitive]) != nil
        gregorian.timeZone = utc ? TimeZone(identifier: "UTC")! : calendar.timeZone
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard parts.isValidDate(in: gregorian) else { return nil }
        return gregorian.date(from: parts)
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
