import XCTest
@testable import SlipCore

final class SlipParserTests: XCTestCase {
    private let qr = "004100060000010103014022000111222233344ABCD125102TH910417DF"

    private func check(_ lines: [String], qr: [String] = [], satang: Int?, _ ymd: [Int]? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
        let slip = SlipParser.parse(lines: lines, qrPayloads: qr)
        XCTAssertEqual(slip?.satang, satang, file: file, line: line)
        let found = slip?.date.map { Calendar.slip.dateComponents([.year, .month, .day], from: $0) }
        XCTAssertEqual(found.map { [$0.year!, $0.month!, $0.day!] }, ymd, file: file, line: line)
    }

    func testValueBelowLabel() {
        check(["โอนเงินสำเร็จ", "12 ธ.ค. 69 14:30 น.", "นาย ก", "ธ.กสิกรไทย", "xxx-x-x1234-x", "เลขที่รายการ:",
               "016346143012ABC01234", "จำนวน:", "1,250.00 บาท", "ค่าธรรมเนียม:", "0.00 บาท"],
              satang: 125_000, [2026, 12, 12])
    }

    func testValueBesideLabel() {
        check(["โอนเงินสำเร็จ", "05 พ.ย. 2569 - 09:05", "รหัสอ้างอิง: 2026110512345", "จำนวนเงิน 89.50"],
              satang: 8_950, [2026, 11, 5])
    }

    func testAmountAndFeeInOneRow() {
        check(["รายการสำเร็จ", "รหัสอ้างอิง A1", "จำนวนเงิน 300.00 บาท ค่าธรรมเนียม 10.00 บาท"], satang: 30_000)
        check(["รายการสำเร็จ", "รหัสอ้างอิง A1", "ค่าธรรมเนียม 10.00 บาท จำนวนเงิน 300.00 บาท"], satang: 30_000)
    }

    func testNoLabelIgnoresFeeAndBalance() {
        check(["500.00 บาท", "ค่าธรรมเนียม", "900.00 บาท", "ยอดคงเหลือ 9,999.00"], qr: [qr], satang: 50_000)
    }

    func testEnglishSlip() {
        check(["Transfer Successful", "3 Jan 2027, 10:15 AM", "Transaction ID: X99", "Amount", "20,000.00 THB", "Fee 0.00 THB"],
              satang: 2_000_000, [2027, 1, 3])
    }

    func testNoisyOCR() {
        // สระอำแยกตัว จุดของเดือนหาย มีช่องว่างเกิน
        check(["โอนเงิน สําเร็จ", "7 มิ.ย 69", "เลขที่ รายการ 1", "จํานวนเงิน 1, 000. 00"], satang: 100_000, [2026, 6, 7])
    }

    func testNumericDateAndImpossibleDate() {
        check(["15/08/2569"] + ["จำนวน 10.00"], qr: [qr], satang: 1_000, [2026, 8, 15])
        check(["31 ก.พ. 69", "จำนวน 10.00"], qr: [qr], satang: 1_000)
    }

    func testAllThaiMonths() {
        let names = ["ม.ค.", "ก.พ.", "มี.ค.", "เม.ย.", "พ.ค.", "มิ.ย.", "ก.ค.", "ส.ค.", "ก.ย.", "ต.ค.", "พ.ย.", "ธ.ค."]
        for (i, name) in names.enumerated() {
            check(["2 \(name) 69", "จำนวน 1.00"], qr: [qr], satang: 100, [2026, i + 1, 2])
        }
    }

    func testNotASlip() {
        check(["กาแฟเย็น 65.00", "รวม 65.00 บาท"], satang: nil)
        check(["โอนเงินสำเร็จ", "รหัสอ้างอิง 1"], satang: nil)
        check(["จำนวนเงิน 500.00"], qr: ["https://example.com"], satang: nil)
        check([], satang: nil)
    }

    func testQRReference() {
        XCTAssertEqual(SlipParser.slipReference(qr), "01400111222233344ABCD12")
        XCTAssertNil(SlipParser.slipReference("00020101021129370016A000000677010111"))
        XCTAssertNil(SlipParser.slipReference("0099"))
    }
}

final class SlipLedgerTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.slip.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func testTotalsPerMonthDuplicatesAndExclusion() {
        var ledger = SlipLedger()
        XCTAssertTrue(ledger.add(Slip(id: "a", satang: 10_050, date: date(2026, 12, 1), reference: "R1")))
        XCTAssertFalse(ledger.add(Slip(id: "b", satang: 10_050, date: date(2026, 12, 1), reference: "R1")))
        XCTAssertTrue(ledger.add(Slip(id: "c", satang: 5_000, date: date(2026, 12, 31))))
        XCTAssertTrue(ledger.add(Slip(id: "d", satang: 700, date: date(2027, 1, 1))))
        let december = Month(date(2026, 12, 15))
        XCTAssertEqual(ledger.total(in: december), 15_050)
        XCTAssertEqual(ledger.total(in: december.adding(1)), 700)
        ledger.update("c") { $0.isExcluded = true }
        XCTAssertEqual(ledger.total(in: december), 10_050)
        XCTAssertEqual(ledger.count(in: december), 1)
        XCTAssertEqual(ledger.slips(in: december).count, 2)
    }

    func testFormatting() {
        XCTAssertEqual(Month(date(2026, 12, 1)).title, "ธันวาคม 2569")
        XCTAssertEqual(bahtText(1_234_550), "฿12,345.50")
    }
}
