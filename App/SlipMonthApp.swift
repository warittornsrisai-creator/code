import AppIntents
import BackgroundTasks
import SwiftUI

private let refreshTaskID = "slipmonth.refresh"

@main
struct SlipMonthApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: Task { await SlipScanner.shared.scan() }
            case .background: scheduleRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(refreshTaskID)) {
            scheduleRefresh()
            await SlipScanner.shared.scan()
        }
    }
}

/// ขอให้ iOS ปลุกแอปมาตรวจรูปใหม่ iOS เป็นผู้เลือกเวลาจริงเอง
private func scheduleRefresh() {
    let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
    request.earliestBeginDate = .now.addingTimeInterval(30 * 60)
    try? BGTaskScheduler.shared.submit(request)
}

/// ใช้ในแอปคำสั่งลัด เช่น ตั้งให้ทำงานเองทุกครั้งที่ปิดแอปธนาคาร
struct ScanSlipsIntent: AppIntent {
    static let title: LocalizedStringResource = "สแกนสลิปใหม่"
    static let description = IntentDescription("หาสลิปใหม่ในรูปภาพ แล้วอัปเดตยอดบนวิดเจ็ต")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let scanner = SlipScanner.shared
        await scanner.scan()
        guard scanner.canRead else { throw ScanError.noAccess }
        return .result(value: bahtText(scanner.ledger.total(in: Month(.now))))
    }

    enum ScanError: Error, CustomLocalizedStringResourceConvertible {
        case noAccess
        var localizedStringResource: LocalizedStringResource { "เปิดแอปสลิปรายเดือนแล้วอนุญาตให้เข้าถึงรูปภาพก่อน" }
    }
}

struct SlipShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ScanSlipsIntent(), phrases: ["สแกนสลิปด้วย \(.applicationName)"],
                    shortTitle: "สแกนสลิปใหม่", systemImageName: "doc.viewfinder")
    }
}
