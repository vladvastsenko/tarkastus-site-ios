import Foundation
@main struct SiteXLSXTests {
    static func main() throws {
        precondition(SiteXLSX.crc32(Data("123456789".utf8)) == 0xCBF43926)
        precondition(SiteXLSX.column(0) == "A" && SiteXLSX.column(26) == "AA")
        let bytes = try SiteXLSX.make(rows: [[.text("Работник"), .text("Hours")], [.text("Ä & <test>"), .number(7.5)], [.text("=1+1"), .number(0)]])
        try bytes.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
