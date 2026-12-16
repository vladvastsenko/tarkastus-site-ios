import Foundation
@main struct SiteXLSXTests {
    static func main() throws {
        precondition(SiteXLSX.crc32(Data("123456789".utf8)) == 0xCBF43926)
        precondition(SiteXLSX.column(0) == "A" && SiteXLSX.column(26) == "AA")
        let bytes = try SiteXLSX.make(rows: [[.text("Работник"), .text("Hours")], [.text("Ä & <test>"), .number(7.5)], [.text("=1+1"), .number(0)]])
        try bytes.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        let archive = try SiteXLSX.zipData([("00-index.pdf",Data("%PDF-test".utf8)),("001-diary.pdf",Data("%PDF-example".utf8)),("SHA256SUMS.txt",Data("test".utf8))])
        try archive.write(to: URL(fileURLWithPath: CommandLine.arguments[1]+".zip"))
        do { _ = try SiteXLSX.zipData([("../bad",Data())]); fatalError("Traversal accepted") } catch {}
        do { _ = try SiteXLSX.zipData([("same",Data()),("same",Data())]); fatalError("Duplicate accepted") } catch {}
    }
}
