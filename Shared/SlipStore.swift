import Foundation

extension Calendar {
    /// ปฏิทินสำหรับคำนวณ (ค.ศ.) ไม่ขึ้นกับว่าเครื่องตั้งเป็นพุทธศักราชหรือไม่
    static var slip: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
}

struct Slip: Codable, Identifiable, Equatable {
    /// localIdentifier ของรูปในแอปรูปภาพ
    var id: String
    var satang: Int
    var date: Date
    var reference: String?
    /// ผู้ใช้สั่งไม่นับ เช่น สลิปที่คนอื่นโอนมาให้
    var isExcluded = false
}

/// เดือนหนึ่งเดือน เช่น 2026-12
struct Month: Hashable, Codable {
    var year: Int
    var month: Int

    init(_ date: Date, calendar: Calendar = .slip) {
        year = calendar.component(.year, from: date)
        month = calendar.component(.month, from: date)
    }

    func start(calendar: Calendar = .slip) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: 1))!
    }

    func adding(_ count: Int, calendar: Calendar = .slip) -> Month {
        Month(calendar.date(byAdding: .month, value: count, to: start(calendar: calendar))!, calendar: calendar)
    }

    /// "ธันวาคม 2569"
    var title: String { format("LLLL yyyy") }
    /// "ธ.ค."
    var shortTitle: String { format("LLL") }

    private func format(_ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .buddhist)
        formatter.locale = Locale(identifier: "th_TH")
        formatter.dateFormat = pattern
        return formatter.string(from: start())
    }
}

/// ข้อมูลทั้งหมดที่แอปเขียนและวิดเจ็ตอ่าน
struct SlipLedger: Codable, Equatable {
    private(set) var slips: [Slip] = []
    /// รูปที่ตรวจแล้ว ทั้งที่เป็นสลิปและไม่เป็น จะได้ไม่ต้องอ่านซ้ำ
    var scannedIDs: Set<String> = []

    /// เพิ่มสลิป คืนค่า false ถ้าเป็นรายการเดียวกับที่มีอยู่แล้ว (รูปเดิม หรือเลขอ้างอิงเดิม)
    @discardableResult
    mutating func add(_ slip: Slip) -> Bool {
        let isDuplicate = slips.contains { $0.id == slip.id || (slip.reference != nil && $0.reference == slip.reference) }
        guard !isDuplicate else { return false }
        slips.append(slip)
        return true
    }

    mutating func update(_ id: String, _ change: (inout Slip) -> Void) {
        guard let index = slips.firstIndex(where: { $0.id == id }) else { return }
        change(&slips[index])
    }

    func slips(in month: Month) -> [Slip] {
        slips.filter { Month($0.date) == month }.sorted { $0.date > $1.date }
    }

    func total(in month: Month) -> Int {
        counted(in: month).reduce(0) { $0 + $1.satang }
    }

    func count(in month: Month) -> Int { counted(in: month).count }

    private func counted(in month: Month) -> [Slip] { slips(in: month).filter { !$0.isExcluded } }
}

func bahtText(_ satang: Int, decimals: Bool = true) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = decimals ? 2 : 0
    formatter.maximumFractionDigits = decimals ? 2 : 0
    return "฿" + (formatter.string(from: NSNumber(value: Double(satang) / 100)) ?? "0")
}

/// เก็บไฟล์ไว้ใน App Group ที่แอปกับวิดเจ็ตใช้ร่วมกัน
enum SlipStore {
    static var groupID: String { Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? "" }

    private static var container: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        #else
        nil
        #endif
    }

    /// false แปลว่ายังไม่ได้เปิด App Group ใน Xcode วิดเจ็ตจะไม่เห็นข้อมูล
    static var isShared: Bool { container != nil }

    private static var fileURL: URL {
        let folder = container ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("ledger.json")
    }

    static func load() -> SlipLedger {
        guard let data = try? Data(contentsOf: fileURL) else { return SlipLedger() }
        return (try? JSONDecoder().decode(SlipLedger.self, from: data)) ?? SlipLedger()
    }

    static func save(_ ledger: SlipLedger) throws {
        try JSONEncoder().encode(ledger).write(to: fileURL, options: .atomic)
    }

    // MARK: - เดือนที่เลือกดูบนวิดเจ็ต (กลับมาเดือนปัจจุบันเองหลัง 10 นาที)

    struct Selection: Codable {
        var month: Month
        var expires: Date
    }

    static var selection: Selection? {
        get {
            UserDefaults(suiteName: groupID)?.data(forKey: "selection")
                .flatMap { try? JSONDecoder().decode(Selection.self, from: $0) }
        }
        set {
            UserDefaults(suiteName: groupID)?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "selection")
        }
    }
}
