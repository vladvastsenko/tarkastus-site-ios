import XCTest
import PDFKit
@testable import TarkastusSite

final class PDFStabilityTests: XCTestCase {
    @MainActor func testActualDiaryPaginationAndEmptyFields() throws {
        var archive=SiteArchive()
        var client=SiteClient();client.name="FIXTURE_CLIENT_84"
        var project=SiteProject(clientID:client.id);project.name="FIXTURE_OBJECT_84"
        var diary=SiteDiary(projectID:project.id)
        diary.workerCount=0
        diary.weather=" "
        diary.workPerformed=(0..<180).map{"FIXTURE_LINE_"+String($0)+" checked observation"}.joined(separator:"\n")+"\nFIXTURE_END_84"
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
        XCTAssertTrue(text.contains("FIXTURE_OBJECT_84"))
        XCTAssertTrue(text.contains("FIXTURE_END_84"))
        XCTAssertTrue(report.lines.contains(SiteLabels.text(26,"ru")+": 0"))
        XCTAssertFalse(text.contains(SiteLabels.text(25,"ru")+":"))
        XCTAssertFalse(text.contains(SiteLabels.text(21,"ru")+":"))
        let bounds=try XCTUnwrap(pdf.page(at:0)).bounds(for:.mediaBox)
        XCTAssertEqual(bounds.width,595,accuracy:2)
        XCTAssertEqual(bounds.height,842,accuracy:2)
    }
}
