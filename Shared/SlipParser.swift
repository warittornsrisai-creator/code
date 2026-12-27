import Foundation

struct ParsedSlip: Equatable {
    var satang: Int
    /// วันที่บนสลิป (nil ถ้าอ่านไม่ออก ให้ใช้วันที่ของรูปแทน)
    var date: Date?
    /// เลขอ้างอิงจาก QR บนสลิป ใช้กันนับซ้ำ
    var reference: String?
}

/// แปลงข้อความที่ OCR อ่านได้จากรูป เป็นข้อมูลสลิปโอนเงินของธนาคารไทย
enum SlipParser {
    /// - Parameters:
    ///   - lines: ข้อความทีละแถว จากบนลงล่าง
    ///   - qrPayloads: ข้อมูลใน QR ทั้งหมดที่พบในรูป
    static func parse(lines rawLines: [String], qrPayloads: [String] = [], calendar: Calendar = .slip) -> ParsedSlip? {
        let lines = rawLines.map(normalize)
        let reference = qrPayloads.lazy.compactMap(slipReference).first
        guard reference != nil || looksLikeSlip(lines), let satang = amount(in: lines) else { return nil }
        return ParsedSlip(satang: satang, date: date(in: lines, calendar: calendar), reference: reference)
    }

    // MARK: - เป็นสลิปหรือไม่

    private static let successWords = ["สำเร็จ", "successful", "completed"]
    private static let referenceWords = ["เลขที่รายการ", "รหัสอ้างอิง", "เลขที่อ้างอิง", "หมายเลขอ้างอิง",
                                         "เลขอ้างอิง", "transactionid", "transactionno", "referenceno",
                                         "referenceid", "refid", "ref.no", "refno"]

    private static func looksLikeSlip(_ lines: [String]) -> Bool {
        let text = lines.map(compact).joined(separator: "\n")
        return successWords.contains(where: text.contains) && referenceWords.contains(where: text.contains)
    }

    /// Mini QR บนสลิปเป็น TLV: แท็ก 00 ครอบ [00: "000001", 01: รหัสธนาคาร, 02: เลขอ้างอิง]
    static func slipReference(_ payload: String) -> String? {
        guard let outer = tlv(payload)["00"] else { return nil }
        let inner = tlv(outer)
        guard inner["00"] == "000001", let bank = inner["01"], let ref = inner["02"], !ref.isEmpty else { return nil }
        return bank + ref
    }

    private static func tlv(_ text: String) -> [String: String] {
        let chars = Array(text)
        var fields: [String: String] = [:]
        var i = 0
        while i + 4 <= chars.count, let length = Int(String(chars[i + 2..<i + 4])), length >= 0,
              i + 4 + length <= chars.count {
            fields[String(chars[i..<i + 2])] = String(chars[i + 4..<i + 4 + length])
            i += 4 + length
        }
        return fields
    }

    // MARK: - จำนวนเงิน

    private static let amountLabels = ["จำนวน", "ยอดเงิน", "ยอดชำระ", "ยอดโอน", "amount", "total"]
    private static let otherLabels = ["ค่าธรรมเนียม", "fee", "คงเหลือ", "ใช้ได้", "balance"]
    private static let money = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(\d{1,3}(?:,\s?\d{3})+|\d+)\.\s?(\d{2})(?![\d.,]*\d)"#)

    private static func amount(in lines: [String]) -> Int? {
        let lines = lines.map { $0.lowercased() }
        // 1) ตัวเลขที่อยู่หลังคำว่า "จำนวนเงิน" ในแถวเดียวกัน หรือใน 2 แถวถัดไป
        for (i, line) in lines.enumerated() where !line.contains("คงเหลือ") && !line.contains("balance") {
            guard let label = amountLabels.lazy.compactMap({ line.range(of: $0) }).first else { continue }
            var tail = String(line[label.upperBound...])
            if let other = otherLabels.compactMap({ tail.range(of: $0)?.lowerBound }).min() {
                tail = String(tail[..<other])
            }
            if let value = values(in: tail).first(where: { $0 > 0 }) { return value }
            for next in lines[(i + 1)...].prefix(2) {
                if isOther(next) { break }
                if let value = values(in: next).first(where: { $0 > 0 }) { return value }
            }
        }
        // 2) สลิปที่ไม่มีป้ายกำกับ: ยอดมากสุดที่ไม่ใช่ค่าธรรมเนียมหรือยอดคงเหลือ
        var best: Int?
        for (i, line) in lines.enumerated() where !isOther(line) {
            if i > 0, isOther(lines[i - 1]), values(in: lines[i - 1]).isEmpty { continue }
            if let value = values(in: line).max(), value > (best ?? 0) { best = value }
        }
        return best
    }

    private static func isOther(_ line: String) -> Bool { otherLabels.contains(where: line.contains) }

    private static func values(in text: String) -> [Int] {
        matches(money, text).compactMap { groups in
            guard let whole = groups[1], let cents = groups[2],
                  let baht = Int(whole.filter(\.isNumber)), baht < 1_000_000_000, let satang = Int(cents) else { return nil }
            return baht * 100 + satang
        }
    }

    // MARK: - วันที่

    private static let months: [[String]] = [
        ["มกราคม", "มค", "jan"], ["กุมภาพันธ์", "กพ", "feb"], ["มีนาคม", "มีค", "mar"],
        ["เมษายน", "เมย", "apr"], ["พฤษภาคม", "พค", "may"], ["มิถุนายน", "มิย", "jun"],
        ["กรกฎาคม", "กค", "jul"], ["สิงหาคม", "สค", "aug"], ["กันยายน", "กย", "sep"],
        ["ตุลาคม", "ตค", "oct"], ["พฤศจิกายน", "พย", "nov"], ["ธันวาคม", "ธค", "dec"],
    ]
    private static let namedDates: [NSRegularExpression] = months.map { names in
        // ตัวย่อยอมให้จุดหรือช่องว่างหายไปหรือเกินมาได้ เพราะ OCR มักอ่านพลาด
        let short = names[1].unicodeScalars.map { String($0) }.joined(separator: #"[.\s]*"#)
        return try! NSRegularExpression(
            pattern: #"(?<!\d)(\d{1,2})\s*(?:"# + names[0] + "|" + short + "|" + names[2] + #"[a-z]*)[.,\s]*(\d{4}|\d{2})(?!\d)"#,
            options: .caseInsensitive)
    }
    private static let numericDate = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})[/-](\d{1,2})[/-](\d{4}|\d{2})(?!\d)"#)
    private static let clock = try! NSRegularExpression(pattern: #"(?<!\d)([01]?\d|2[0-3])[:.]([0-5]\d)(?![\d,])"#)

    private static func date(in lines: [String], calendar: Calendar) -> Date? {
        for line in lines {
            for (index, regex) in namedDates.enumerated() {
                if let m = matches(regex, line).first,
                   let date = makeDate(day: m[1], month: index + 1, year: m[2], rest: after(m[0], in: line), calendar) {
                    return date
                }
            }
            if let m = matches(numericDate, line).first, let month = m[2].flatMap({ Int($0) }),
               let date = makeDate(day: m[1], month: month, year: m[3], rest: after(m[0], in: line), calendar) {
                return date
            }
        }
        return nil
    }

    private static func after(_ match: String?, in line: String) -> String {
        guard let match, let range = line.range(of: match) else { return "" }
        return String(line[range.upperBound...])
    }

    private static func makeDate(day: String?, month: Int, year: String?, rest: String, _ calendar: Calendar) -> Date? {
        guard let day = day.flatMap({ Int($0) }), var year = year.flatMap({ Int($0) }) else { return nil }
        if year < 100 { year += year >= 60 ? 2500 : 2000 } // 69 = พ.ศ. 2569, 26 = ค.ศ. 2026
        if year >= 2400 { year -= 543 }
        guard (2015...2100).contains(year) else { return nil }
        var parts = DateComponents(year: year, month: month, day: day, hour: 12)
        if let time = matches(clock, rest).first {
            parts.hour = time[1].flatMap { Int($0) }
            parts.minute = time[2].flatMap { Int($0) }
        }
        // วันที่ที่ไม่มีจริง เช่น 31 ก.พ. จะถูกปัดไปเดือนอื่น จึงต้องตรวจกลับ
        guard let date = calendar.date(from: parts),
              calendar.component(.month, from: date) == month, calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    // MARK: - ตัวช่วย

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> [[String?]] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
        }
    }

    /// สระอำที่ OCR แยกเป็นนิคหิต + สระอา ให้กลับเป็นตัวเดียว
    private static func normalize(_ line: String) -> String {
        line.replacingOccurrences(of: "\u{0E4D}\u{0E32}", with: "\u{0E33}", options: .literal)
    }

    private static func compact(_ line: String) -> String {
        String(line.lowercased().filter { !$0.isWhitespace })
    }
}
