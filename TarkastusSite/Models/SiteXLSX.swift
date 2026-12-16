import Foundation

// Minimal standards-based XLSX: inline strings (never formulas), numeric hour/minute
// cells, and a ZIP container using the uncompressed method. No network or SDK.
enum SiteXLSX {
    enum Cell { case text(String), number(Double) }
    enum Failure: Error { case invalid, tooLarge }
    static func xml(_ raw: String) -> String {
        let valid = raw.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13 ||
            (0x20...0xD7FF).contains($0.value) || (0xE000...0xFFFD).contains($0.value) ||
            (0x10000...0x10FFFF).contains($0.value)
        }
        let text = String(String.UnicodeScalarView(valid))
        return text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
    static func column(_ index: Int) -> String {
        var value = index + 1
        var name = ""
        while value > 0 {
            value -= 1
            name = String(UnicodeScalar(65 + value % 26)!) + name
            value /= 26
        }
        return name
    }
    static func make(rows: [[Cell]]) throws -> Data {
        guard !rows.isEmpty, rows.count <= 100_000, rows.allSatisfy({ $0.count <= 64 }) else { throw Failure.invalid }
        let declaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
        var sheet = declaration + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
        for (r, row) in rows.enumerated() {
            sheet += "<row r=\"\(r+1)\">"
            for (c, cell) in row.enumerated() {
                let address = column(c) + String(r + 1)
                switch cell {
                case .text(let value):
                    sheet += "<c r=\"\(address)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(String(value.prefix(32767))))</t></is></c>"
                case .number(let value):
                    guard value.isFinite else { throw Failure.invalid }
                    sheet += "<c r=\"\(address)\"><v>\(value)</v></c>"
                }
            }
            sheet += "</row>"
            guard sheet.utf8.count <= 48 * 1024 * 1024 else { throw Failure.tooLarge }
        }
        sheet += "</sheetData></worksheet>"
        return try zip([
            ("[Content_Types].xml", declaration + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/></Types>"),
            ("_rels/.rels", declaration + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", declaration + "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"Time\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels", declaration + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"),
            ("xl/worksheets/sheet1.xml", sheet)
        ])
    }
    private static let table: [UInt32] = (0..<256).map { i in
        var crc = UInt32(i)
        for _ in 0..<8 { crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1 }
        return crc
    }
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data { crc = (crc >> 8) ^ table[Int((crc ^ UInt32(byte)) & 0xFF)] }
        return crc ^ 0xFFFFFFFF
    }
    private static func u16(_ n: UInt16, _ d: inout Data) {
        d.append(UInt8(truncatingIfNeeded: n)); d.append(UInt8(truncatingIfNeeded: n >> 8))
    }
    private static func u32(_ n: UInt32, _ d: inout Data) {
        u16(UInt16(truncatingIfNeeded: n), &d); u16(UInt16(truncatingIfNeeded: n >> 16), &d)
    }
    private static func zip(_ entries: [(String, String)]) throws -> Data {
        try zipData(entries.map { ($0.0, Data($0.1.utf8)) })
    }
    static func zipData(_ entries: [(String, Data)]) throws -> Data {
        guard !entries.isEmpty, entries.count <= 202, Set(entries.map { $0.0 }).count == entries.count else { throw Failure.invalid }
        var data = Data(), directory = Data()
        let limit = 64 * 1024 * 1024
        for (path, body) in entries {
            let name = Data(path.utf8)
            guard !path.isEmpty, name.count <= 240, !path.hasPrefix("/"), !path.contains("\\"),
                  path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  name.allSatisfy({ $0 >= 32 && $0 < 127 }) else { throw Failure.invalid }
            guard body.count <= limit, data.count <= limit - body.count - name.count - 30 else { throw Failure.tooLarge }
            let offset = UInt32(data.count), size = UInt32(body.count), crc = crc32(body), length = UInt16(name.count)
            u32(0x04034b50, &data); u16(20, &data); u16(0, &data); u16(0, &data)
            u16(0, &data); u16(33, &data); u32(crc, &data); u32(size, &data); u32(size, &data)
            u16(length, &data); u16(0, &data); data.append(name); data.append(body)
            u32(0x02014b50, &directory); u16(20, &directory); u16(20, &directory)
            u16(0, &directory); u16(0, &directory); u16(0, &directory); u16(33, &directory)
            u32(crc, &directory); u32(size, &directory); u32(size, &directory)
            u16(length, &directory); u16(0, &directory); u16(0, &directory); u16(0, &directory); u16(0, &directory)
            u32(0, &directory); u32(offset, &directory); directory.append(name)
        }
        guard data.count <= limit - directory.count - 22 else { throw Failure.tooLarge }
        let offset = UInt32(data.count), count = UInt16(entries.count), size = UInt32(directory.count)
        data.append(directory)
        u32(0x06054b50, &data); u16(0, &data); u16(0, &data); u16(count, &data); u16(count, &data)
        u32(size, &data); u32(offset, &data); u16(0, &data)
        return data
    }
}
