import Observation
import Photos
import Vision
import WidgetKit

/// ค้นหาสลิปในแอปรูปภาพ อ่านในเครื่องทั้งหมด ไม่ส่งรูปออกไปไหน
@MainActor @Observable
final class SlipScanner {
    static let shared = SlipScanner()

    /// ย้อนดูรูปกี่เดือน (รวมเดือนปัจจุบัน)
    private static let monthsBack = 6

    private(set) var ledger = SlipStore.load()
    private(set) var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var isScanning = false
    private(set) var remaining = 0
    private(set) var errorText: String?

    var canRead: Bool { access == .authorized || access == .limited }

    func requestAccess() async {
        access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// ตรวจเฉพาะรูปที่ยังไม่เคยตรวจ จากใหม่ไปเก่า
    func scan() async {
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard canRead, !isScanning else { return }
        isScanning = true
        errorText = nil
        defer {
            isScanning = false
            remaining = 0
        }

        let assets = newAssets()
        remaining = assets.count
        var unsaved = 0
        var failed = 0
        for asset in assets {
            if Task.isCancelled { break }
            do {
                let parsed = try await Self.read(asset)
                ledger.scannedIDs.insert(asset.localIdentifier)
                if let parsed {
                    ledger.add(Slip(id: asset.localIdentifier, satang: parsed.satang,
                                    date: Self.date(of: parsed, photo: asset.creationDate), reference: parsed.reference))
                }
                unsaved += 1
            } catch {
                failed += 1 // เช่น รูปยังอยู่บน iCloud และไม่มีเน็ต จะลองใหม่ครั้งหน้า
            }
            remaining -= 1
            if unsaved >= 20 {
                save()
                unsaved = 0
            }
        }
        if unsaved > 0 { save() }
        if failed > 0 { errorText = "อ่านไม่ได้ \(failed) รูป จะลองใหม่ครั้งหน้า" }
    }

    func setExcluded(_ slip: Slip, _ isExcluded: Bool) {
        ledger.update(slip.id) { $0.isExcluded = isExcluded }
        save()
    }

    func setAmount(_ slip: Slip, satang: Int) {
        ledger.update(slip.id) { $0.satang = satang }
        save()
    }

    private func save() {
        do {
            try SlipStore.save(ledger)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            errorText = "บันทึกไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    private func newAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        let since = Month(.now).adding(1 - Self.monthsBack).start()
        options.predicate = NSPredicate(format: "creationDate >= %@", since as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var assets: [PHAsset] = []
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            // สลิปเป็นรูปแนวตั้งและเล็กกว่ารูปจากกล้อง
            let isSlipShaped = asset.pixelHeight >= asset.pixelWidth && asset.pixelWidth <= 2000
            if isSlipShaped, !self.ledger.scannedIDs.contains(asset.localIdentifier) { assets.append(asset) }
        }
        return assets
    }

    /// ใช้วันที่บนสลิป ถ้าอ่านไม่ออกหรือเป็นไปไม่ได้ (หลังวันที่บันทึกรูป) ใช้วันที่ของรูป
    private static func date(of slip: ParsedSlip, photo: Date?) -> Date {
        let photo = photo ?? .now
        guard let date = slip.date, date <= photo.addingTimeInterval(86_400) else { return photo }
        return date
    }

    // MARK: - อ่านรูป

    private nonisolated static func read(_ asset: PHAsset) async throws -> ParsedSlip? {
        let (data, orientation) = try await imageData(of: asset)
        return try autoreleasepool {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = false
            let supported = try text.supportedRecognitionLanguages()
            text.recognitionLanguages = ["th-TH", "en-US"].filter(supported.contains)
            let codes = VNDetectBarcodesRequest()
            codes.symbologies = [.qr]
            try VNImageRequestHandler(data: data, orientation: orientation).perform([text, codes])
            return SlipParser.parse(lines: rows(text.results ?? []),
                                    qrPayloads: (codes.results ?? []).compactMap(\.payloadStringValue))
        }
    }

    /// รวมข้อความที่อยู่ระดับเดียวกันเป็นแถวเดียว เช่น "จำนวนเงิน" ทางซ้ายกับยอดทางขวา
    private nonisolated static func rows(_ observations: [VNRecognizedTextObservation]) -> [String] {
        var rows: [[VNRecognizedTextObservation]] = []
        for item in observations.sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
            if let first = rows.last?.first,
               abs(first.boundingBox.midY - item.boundingBox.midY) < min(first.boundingBox.height, item.boundingBox.height) / 2 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { row in
            row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
        }
    }

    private nonisolated static func imageData(of asset: PHAsset) async throws -> (Data, CGImagePropertyOrientation) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, orientation, info in
                if let data {
                    continuation.resume(returning: (data, orientation))
                } else {
                    continuation.resume(throwing: info?[PHImageErrorKey] as? Error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }
}
