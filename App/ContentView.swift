import SwiftUI

struct ContentView: View {
    private let scanner = SlipScanner.shared
    @State private var month = Month(.now)
    @State private var editing: Slip?
    @State private var amountText = ""

    var body: some View {
        NavigationStack {
            Group {
                if scanner.canRead {
                    list
                } else {
                    permission
                }
            }
            .navigationTitle("สลิปรายเดือน")
        }
        .alert("แก้ยอดเงิน", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
               presenting: editing) { slip in
            TextField("จำนวนเงิน", text: $amountText).keyboardType(.decimalPad)
            Button("ยกเลิก", role: .cancel) {}
            Button("บันทึก") {
                if let baht = Decimal(string: amountText.replacingOccurrences(of: ",", with: "")), baht > 0, baht < 1_000_000_000 {
                    scanner.setAmount(slip, satang: NSDecimalNumber(decimal: baht * 100).intValue)
                }
            }
        }
    }

    private var list: some View {
        List {
            Section { header }
            if scanner.isScanning {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("กำลังตรวจรูป เหลือ \(scanner.remaining) รูป")
                }
            }
            if scanner.access == .limited {
                Label("อนุญาตไว้เฉพาะบางรูป สลิปใหม่จะไม่ถูกนับเอง ให้เปลี่ยนเป็นทุกรูปในการตั้งค่า", systemImage: "exclamationmark.triangle")
                settingsLink
            }
            if !SlipStore.isShared {
                Label("ยังไม่ได้เปิด App Group ใน Xcode วิดเจ็ตจึงยังไม่เห็นยอด", systemImage: "exclamationmark.triangle")
            }
            if let error = scanner.errorText {
                Label(error, systemImage: "exclamationmark.triangle")
            }
            Section {
                let slips = scanner.ledger.slips(in: month)
                if slips.isEmpty {
                    Text("ไม่มีสลิปในเดือนนี้").foregroundStyle(.secondary)
                }
                ForEach(slips) { row($0) }
            } footer: {
                Text("แตะเพื่อแก้ยอด ปัดซ้ายเพื่อไม่นับ เช่น สลิปที่คนอื่นโอนให้เรา")
            }
        }
        .refreshable { await scanner.scan() }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                Button("เดือนก่อน", systemImage: "chevron.left") { month = month.adding(-1) }
                Spacer()
                Text(month.title).font(.headline)
                Spacer()
                Button("เดือนถัดไป", systemImage: "chevron.right") { month = month.adding(1) }
                    .disabled(month == Month(.now))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            Text(bahtText(scanner.ledger.total(in: month)))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("\(scanner.ledger.count(in: month)) สลิป").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func row(_ slip: Slip) -> some View {
        Button {
            amountText = String(format: "%.2f", Double(slip.satang) / 100)
            editing = slip
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(slip.date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "th_TH"))))
                    if slip.isExcluded { Text("ไม่นับ").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(bahtText(slip.satang)).monospacedDigit().strikethrough(slip.isExcluded)
            }
            .foregroundStyle(slip.isExcluded ? .secondary : .primary)
        }
        .swipeActions {
            Button(slip.isExcluded ? "นับ" : "ไม่นับ") { scanner.setExcluded(slip, !slip.isExcluded) }
                .tint(slip.isExcluded ? .green : .orange)
        }
    }

    private var permission: some View {
        ContentUnavailableView {
            Label("ขอดูรูปภาพเพื่อหาสลิป", systemImage: "photo.on.rectangle")
        } description: {
            Text("แอปอ่านสลิปในเครื่องนี้เท่านั้น ไม่ส่งรูปออกไปไหน เลือก “อนุญาตทุกรูป” เพื่อให้นับสลิปใหม่ได้เอง")
        } actions: {
            if scanner.access == .notDetermined {
                Button("อนุญาต") {
                    Task {
                        await scanner.requestAccess()
                        await scanner.scan()
                    }
                }
                .buttonStyle(.borderedProminent)
            } else {
                settingsLink
            }
        }
    }

    private var settingsLink: some View {
        Link("เปิดการตั้งค่า", destination: URL(string: UIApplication.openSettingsURLString)!)
    }
}
