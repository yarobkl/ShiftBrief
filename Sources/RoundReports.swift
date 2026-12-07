import UIKit

struct RoundRow: Identifiable, Codable, Equatable {
    var id = UUID()
    var bin = ""
    var location = ""
    var area = ""
    var action = ""
    var performedBy = ""
    var loggedBy = ""
    var performedAt = Date.now
    var loggedAt = Date.now
    var checkedBy: String?
    var checkedAt: Date?
    var status = "À vérifier"
}

enum RoundReports {
    static func filter(_ rows: [RoundRow], start: Date, end: Date, area: String, calendar: Calendar = .current) -> [RoundRow] {
        let start = calendar.startOfDay(for: start)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) ?? end
        return rows.filter { $0.performedAt >= start && $0.performedAt < end && (area.isEmpty || $0.area == area) }
            .sorted { $0.performedAt < $1.performedAt }
    }
    static func xlsx(_ rows: [RoundRow]) -> Data {
        let titles = ["Date et heure", "Rayon", "N° de bac", "Adresse / emplacement", "Action", "Statut", "Effectué par", "Saisi par", "Saisi le", "Vérifié par", "Vérifié le"]
        var sheetRows = "<row r=\"1\">" + titles.enumerated().map { cell(column: $0.offset, row: 1, value: $0.element) }.joined() + "</row>"
        for (i, row) in rows.enumerated() {
            let r = i + 2
            let strings: [String?] = [nil, row.area, row.bin, row.location, row.action, row.status, row.performedBy, row.loggedBy, nil, row.checkedBy, nil]
            let dates = [0: row.performedAt, 8: row.loggedAt]
            var cells = ""
            for (col, value) in strings.enumerated() {
                if let date = dates[col] ?? (col == 10 ? row.checkedAt : nil) {
                    let serial = date.timeIntervalSince1970 / 86400 + 25569 + Double(TimeZone.current.secondsFromGMT(for: date)) / 86400
                    cells += "<c r=\"\(colName(col))\(r)\" s=\"1\"><v>\(serial)</v></c>"
                } else if let value { cells += cell(column: col, row: r, value: value) }
            }
            sheetRows += "<row r=\"\(r)\">\(cells)</row>"
        }
        let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let pRel = "http://schemas.openxmlformats.org/package/2006/relationships"
        return StoredZip.encode([
            ("[Content_Types].xml", """
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>
            """),
            ("_rels/.rels", "<Relationships xmlns=\"\(pRel)\"><Relationship Id=\"rId1\" Type=\"\(rel)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", "<workbook xmlns=\"\(ns)\" xmlns:r=\"\(rel)\"><sheets><sheet name=\"Rondes\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels", "<Relationships xmlns=\"\(pRel)\"><Relationship Id=\"rId1\" Type=\"\(rel)/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"\(rel)/styles\" Target=\"styles.xml\"/></Relationships>"),
            ("xl/styles.xml", """
            <styleSheet xmlns="\(ns)"><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="22" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
            """),
            ("xl/worksheets/sheet1.xml", "<worksheet xmlns=\"\(ns)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols><col min=\"1\" max=\"11\" width=\"21\" customWidth=\"1\"/></cols><sheetData>\(sheetRows)</sheetData><autoFilter ref=\"A1:K\(rows.count + 1)\"/></worksheet>")
        ])
    }
    static func pdf(_ rows: [RoundRow]) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y: CGFloat = 0
            func label(_ text: String, _ font: UIFont) {
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
                let text = text as NSString
                let h = ceil(text.boundingRect(with: CGSize(width: 507, height: 300), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil).height)
                text.draw(with: CGRect(x: 44, y: y, width: 507, height: h + 2), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil)
                y += h + 6
            }
            func start() {
                context.beginPage(); y = 44
                label("ShiftBrief · Rondes terrain", .boldSystemFont(ofSize: 24))
                label("Compte rendu des interventions déclarées. Ne remplace pas le registre officiel.", .systemFont(ofSize: 11))
                y += 14
            }
            start()
            for row in rows {
                if y > 640 { start() }
                label("\(row.area) · Bac \(row.bin) · Adresse \(row.location)", .boldSystemFont(ofSize: 14))
                label("\(row.action) · \(row.status) · \(row.performedAt.formatted())", .systemFont(ofSize: 12))
                label("Effectué : \(row.performedBy) | Saisi : \(row.loggedBy), \(row.loggedAt.formatted())", .systemFont(ofSize: 11))
                if let who = row.checkedBy, let date = row.checkedAt {
                    label("Vérifié : \(who), \(date.formatted())", .systemFont(ofSize: 11))
                }
                y += 15
            }
        }
    }
    private static func colName(_ i: Int) -> String { String(UnicodeScalar(65 + i)!) }
    private static func cell(column: Int, row: Int, value: String) -> String {
        let safe = String(String.UnicodeScalarView(value.unicodeScalars.filter { ($0.value >= 32 && $0.value != 0xfffe && $0.value != 0xffff) || [9, 10, 13].contains($0.value) })).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        return "<c r=\"\(colName(column))\(row)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(safe)</t></is></c>"
    }
}

private enum StoredZip {
    static func encode(_ files: [(String, String)]) -> Data {
        var zip = Data(), directory = Data()
        for (path, xml) in files {
            let name = Data(path.utf8), bytes = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?>" + xml).utf8)
            let crc = bytes.reduce(UInt32.max) { state, byte in
                var c = state ^ UInt32(byte)
                for _ in 0..<8 { c = (c >> 1) ^ (c & 1 == 0 ? 0 : 0xEDB88320) }
                return c
            } ^ UInt32.max
            let offset = UInt32(zip.count), size = UInt32(bytes.count), nameLength = UInt16(name.count)
            zip.le(UInt32(0x04034b50)); zip.le(UInt16(20))
            for v in [UInt16(0x0800), 0, 0, 33] { zip.le(v) }
            zip.le(crc); zip.le(size); zip.le(size); zip.le(nameLength); zip.le(UInt16(0))
            zip.append(name); zip.append(bytes)
            directory.le(UInt32(0x02014b50))
            for v in [UInt16(20), 20, 0x0800, 0, 0, 33] { directory.le(v) }
            directory.le(crc); directory.le(size); directory.le(size); directory.le(nameLength)
            for _ in 0..<4 { directory.le(UInt16(0)) }
            directory.le(UInt32(0)); directory.le(offset); directory.append(name)
        }
        let start = UInt32(zip.count)
        zip.append(directory); zip.le(UInt32(0x06054b50))
        zip.le(UInt16(0)); zip.le(UInt16(0)); zip.le(UInt16(files.count)); zip.le(UInt16(files.count))
        zip.le(UInt32(directory.count)); zip.le(start); zip.le(UInt16(0))
        return zip
    }
}
private extension Data {
    mutating func le<T: FixedWidthInteger>(_ i: T) {
        var n = i.littleEndian
        Swift.withUnsafeBytes(of: &n) { append(contentsOf: $0) }
    }
}
