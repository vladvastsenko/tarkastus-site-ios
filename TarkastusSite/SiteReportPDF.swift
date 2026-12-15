import UIKit
import CoreText
import PDFKit
import SwiftUI

enum SiteReportPDF {
    static func render(_ report: SiteReportContent, a3: Bool, photoCount: Int) throws -> Data {
        guard [4,9].contains(photoCount) else { throw SiteDataError.invalid }
        let page = CGRect(x: 0, y: 0, width: a3 ? 842 : 595, height: a3 ? 1191 : 842)
        let rect = CGRect(x: 36, y: 54, width: page.width-72, height: page.height-102)
        let text = NSAttributedString(string: report.lines.joined(separator: "\n"), attributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.black])
        let setter = CTFramesetterCreateWithAttributedString(text)
        let path = CGPath(rect: CGRect(origin:.zero,size:rect.size), transform:nil)
        var ranges: [CFRange] = []
        var offset = 0
        while offset < text.length {
            let frame = CTFramesetterCreateFrame(setter, CFRange(location:offset,length:0), path, nil)
            let range = CTFrameGetVisibleStringRange(frame)
            guard range.length > 0, ranges.count < 200 else { throw SiteDataError.invalid }
            ranges.append(range); offset += range.length
        }
        let photoPages = report.photos.reduce(0) { $0 + ($1.items.count+photoCount-1)/photoCount }
        let total = ranges.count+photoPages
        guard total > 0, total <= 200 else { throw SiteDataError.invalid }
        let renderer = UIGraphicsPDFRenderer(bounds:page)
        var failure: Error?
        var index = 0
        let data = renderer.pdfData { context in
            func begin() {
                context.beginPage(); index += 1
                let style: [NSAttributedString.Key:Any] = [.font:UIFont.boldSystemFont(ofSize:10),.foregroundColor:UIColor.darkGray]
                ("Tarkastus Site · "+report.title as NSString).draw(in:CGRect(x:36,y:22,width:page.width-72,height:24),withAttributes:style)
                ("\(index)/\(total)" as NSString).draw(at:CGPoint(x:36,y:page.height-28),withAttributes:style)
            }
            for range in ranges {
                begin()
                let frame=CTFramesetterCreateFrame(setter,range,path,nil)
                let cg=context.cgContext
                cg.saveGState(); cg.textMatrix = .identity
                cg.translateBy(x:rect.minX,y:rect.maxY); cg.scaleBy(x:1,y:-1)
                CTFrameDraw(frame,cg); cg.restoreGState()
            }
            let columns = photoCount==4 ? 2 : 3
            let cellW=rect.width/CGFloat(columns), cellH=(rect.height-32)/CGFloat(columns)
            for (groupIndex,group) in report.photos.enumerated() {
                for start in stride(from:0,to:group.items.count,by:photoCount) {
                    begin()
                    (group.title as NSString).draw(in:CGRect(x:rect.minX,y:rect.minY,width:rect.width,height:28),withAttributes:[.font:UIFont.boldSystemFont(ofSize:11)])
                    for i in start..<min(start+photoCount,group.items.count) {
                        do {
                            let photo=group.items[i]
                            guard let image=UIImage(data:try SitePhotoStore.read(photo)), image.size.width>0, image.size.height>0 else { throw SiteDataError.invalid }
                            let pos=i-start
                            let box=CGRect(x:rect.minX+CGFloat(pos%columns)*cellW+5,y:rect.minY+32+CGFloat(pos/columns)*cellH+5,width:cellW-10,height:cellH-28)
                            let scale=min(box.width/image.size.width,box.height/image.size.height)
                            let size=CGSize(width:image.size.width*scale,height:image.size.height*scale)
                            image.draw(in:CGRect(x:box.midX-size.width/2,y:box.midY-size.height/2,width:size.width,height:size.height))
                            ("\(groupIndex+1).\(i+1)" as NSString).draw(at:CGPoint(x:box.minX,y:box.maxY+3),withAttributes:[.font:UIFont.systemFont(ofSize:10)])
                        } catch { failure=error; return }
                    }
                }
            }
        }
        if let failure { throw failure }
        guard data.count <= SiteDocument.maxBytes, let pdf=PDFDocument(data:data), pdf.pageCount==total else { throw SiteDataError.invalid }
        return data
    }
}
struct SiteReportView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language="en"
    let projectID: UUID
    @State private var kind: SiteReportKind = .diary
    @State private var pdfLanguage = ""
    @State private var currency = ""
    @State private var from = ""
    @State private var to = ""
    @State private var a3 = false
    @State private var photoCount = 4
    @State private var photos = true
    @State private var profile = false
    @State private var preview: SiteReportPreviewData?
    private func t(_ k:Int)->String { SiteLabels.text(k,language) }
    var body: some View {
        Form {
            Picker(t(278),selection:$kind) {
                ForEach(SiteReportKind.allCases,id:\.self) { k in Text(k.title(language:language,label:t)).tag(k) }
            }
            Picker(t(23),selection:$pdfLanguage) { ForEach(SiteLabels.languages,id:\.self) { Text(SiteLabels.languageName($0)).tag($0) } }
            if [.finance,.estimates,.purchases].contains(kind) {
                Picker(t(107),selection:$currency) { ForEach(SiteMoney.currencies,id:\.self) { Text($0).tag($0) } }
            }
            if kind == .diary || kind == .time {
                TextField(t(39),text:$from); TextField(t(40),text:$to)
            }
            Toggle("A3",isOn:$a3)
            Toggle(t(33),isOn:$photos)
            if photos { Picker(t(33),selection:$photoCount) { Text("4 / page").tag(4); Text("9 / page").tag(9) } }
            Toggle(t(321),isOn:$profile)
            Text(t(232)).font(.caption)
            Button(t(37)) {
                do {
                    let report=try SiteReportBuilder.build(kind,archive:store.archive,projectID:projectID,language:pdfLanguage,currency:currency,
                        from:kind == .diary || kind == .time ? from : "",to:kind == .diary || kind == .time ? to : "",includePhotos:photos,includeProfile:profile) { SiteLabels.text($0,pdfLanguage) }
                    let data=try SiteReportPDF.render(report,a3:a3,photoCount:photoCount)
                    preview=SiteReportPreviewData(data:data,title:report.title)
                } catch { store.error=error.localizedDescription }
            }.disabled(!store.available || pdfLanguage.isEmpty || currency.isEmpty)
        }.navigationTitle(t(37))
            .onAppear {
                if pdfLanguage.isEmpty { pdfLanguage=SiteLabels.languages.contains(store.archive.profile.documentLanguage) ? store.archive.profile.documentLanguage : language }
                if currency.isEmpty { currency=SiteMoney.currencies.contains(store.archive.profile.currency) ? store.archive.profile.currency : "EUR" }
            }
            .sheet(item:$preview) { value in SiteGeneratedPDFView(value:value,projectID:projectID) }
    }
}
struct SiteReportPreviewData: Identifiable {
    let id=UUID()
    let data:Data
    let title:String
}
struct SiteGeneratedPDFView: View {
    @EnvironmentObject private var store:SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language="en"
    let value:SiteReportPreviewData
    let projectID:UUID
    @State private var pdf:PDFDocument?
    @State private var saved:URL?
    var body:some View {
        NavigationStack {
            VStack {
                if let pdf { SitePDFCanvas(document:pdf,marks:[],marking:false,onMark:{_,_,_ in}) }
                if let saved { ShareLink(item:saved) }
                else {
                    Button(SiteLabels.text(41,language)) { save() }.buttonStyle(.borderedProminent).disabled(pdf==nil || !store.available)
                }
            }.navigationTitle(value.title)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button(SiteLabels.text(15,language)) { dismiss() } } }
                .task { pdf=PDFDocument(data:value.data) }
        }
    }
    private func save() {
        do {
            guard let pdf, let project=store.archive.projects.first(where:{$0.id==projectID}) else { throw SiteDataError.invalid }
            let title=SiteDocumentStore.safeName(project.name+"_"+value.title+"_"+SiteDate.key(Date()))
            let doc=try SiteDocumentStore.persist(value.data,title:title,project:projectID,kind:.report,pages:pdf.pageCount)
            if store.update({$0.saveDocument(doc)}) { saved=try SiteDocumentStore.verifiedURL(doc) }
        } catch { store.error=error.localizedDescription }
    }
}
