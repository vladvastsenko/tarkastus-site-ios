import XCTest
import PDFKit
@testable import TarkastusSite

final class PDFStabilityTests: XCTestCase {
    @MainActor func testActualDiaryPaginationAndEmptyFields() throws {
        var archive=SiteArchive()
        var client=SiteClient();client.name="CLIENTZEBRA"
        var project=SiteProject(clientID:client.id);project.name="OBJECTZEBRA Кирпич Проверка Ελληνικά Šķūnis"
        var diary=SiteDiary(projectID:project.id)
        diary.workerCount=0
        diary.weather=" "
        // Alphabetic tokens avoid PDFKit's reordering of punctuation fragments.
        // Every line has its own token so lost middle pages also fail the test.
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var tokens: [String] = []
        for index in 0..<180 {
            let first = String(alphabet[index / 26])
            let second = String(alphabet[index % 26])
            let token = "OBSERVATION" + first + second + "ZEBRA"
            tokens.append(token)
        }
        let observations = tokens.map { $0 + " checked observation" }.joined(separator: "\n") + "\nENDZEBRA"
        diary.workPerformed = observations
        archive.clients=[client];archive.projects=[project];archive.diary=[diary]
        let report=try SiteReportBuilder.build(.diary,archive:archive,projectID:project.id,language:"ru",currency:"EUR"){SiteLabels.text($0,"ru")}
        let bytes=try SiteReportPDF.render(report,a3:false,photoCount:4,language:"ru")
        let pdf=try XCTUnwrap(PDFDocument(data:bytes))
        let text=try XCTUnwrap(pdf.string)
        let generated=XCTAttachment(data:bytes,uniformTypeIdentifier:"com.adobe.pdf")
        generated.name="Site-generated-regression.pdf";generated.lifetime = .keepAlways;add(generated)
        let extracted=XCTAttachment(string:text)
        extracted.name="Extracted PDF text";extracted.lifetime = .keepAlways;add(extracted)
        print("Site PDF pages: \(pdf.pageCount), extracted text length: \(text.count), sample: \(text.prefix(300))")
        XCTAssertGreaterThan(text.trimmingCharacters(in:.whitespacesAndNewlines).count,100)
        XCTAssertGreaterThan(pdf.pageCount,1)
        let compact=String(text.filter{!$0.isWhitespace})
        for word in ["Кирпич", "Проверка", "Ελληνικά", "Šķūnis"] {
            XCTAssertTrue(compact.precomposedStringWithCanonicalMapping.contains(word), "Multilingual PDF text lost: " + word)
        }
        XCTAssertTrue(compact.contains("OBJECTZEBRA"),"Object is absent")
        XCTAssertTrue(compact.contains("ENDZEBRA"),"Last observation is absent")
        let missing=tokens.filter{!compact.contains($0)}
        XCTAssertTrue(missing.isEmpty,"Lost observation lines: "+missing.joined(separator:", "))
        XCTAssertTrue(report.lines.contains(where:{$0.contains("OBJECTZEBRA")}))
        XCTAssertFalse(report.lines.contains(where:{$0.hasPrefix(SiteLabels.text(25,"ru")+":") || $0.hasPrefix(SiteLabels.text(21,"ru")+":")}))
        XCTAssertTrue(report.lines.contains(SiteLabels.text(26,"ru")+": 0"))
        XCTAssertFalse(text.contains(SiteLabels.text(25,"ru")+":"))
        XCTAssertFalse(text.contains(SiteLabels.text(21,"ru")+":"))
        let bounds=try XCTUnwrap(pdf.page(at:0)).bounds(for:.mediaBox)
        XCTAssertEqual(bounds.width,595,accuracy:2)
        XCTAssertEqual(bounds.height,842,accuracy:2)
    }
}
