import UIKit
import CoreText
import PDFKit
import SwiftUI

enum SiteReportPDF {
    // Match the verified Cloud PDF font for Latin, Cyrillic and Greek text.
    // Use identical fonts for layout measurement and drawing.
    private static func pdfFont(_ size: CGFloat, bold: Bool = false) -> UIFont {
        UIFont(name: bold ? "Arial-BoldMT" : "ArialMT", size: size)
            ?? (bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size))
    }
    private struct Item {
        let placement: SitePDFPlacement
        let text: String
        let image: UIImage?
        let height: CGFloat
    }
    static func render(_ report: SiteReportContent, a3: Bool, photoCount: Int,
                       profile: SiteProfile = SiteProfile(), layout: SitePDFLayout = SitePDFLayout(),
                       language: String = "en", uiLanguage: String = "en", includeDetails: Bool = false,
                       includeSignature: Bool = false) throws -> Data {
        guard SitePDFLayout.photoCounts.contains(photoCount) else { throw SiteDataError.invalid }
        let page = CGRect(x: 0, y: 0, width: a3 ? 842 : 595, height: a3 ? 1191 : 842)
        guard layout.valid else { throw SiteDataError.invalid }
        let columnWidth = (page.width - 88) / 2
        let smallFont = pdfFont(10)
        var items: [Item] = []
        let values: [SitePDFField: String] = [
            .firstName: profile.firstName, .lastName: profile.lastName, .role: profile.role,
            .company: profile.company, .businessID: profile.businessID, .phone: profile.phone,
            .email: profile.email, .address: profile.address,
            .uiLanguage: Locale(identifier: language).localizedString(forIdentifier: uiLanguage) ?? uiLanguage,
            .header: layout.header, .footer: layout.footer
        ]
        if includeDetails {
            for field in SitePDFField.allCases {
                let placement = layout.placement(field)
                guard placement.enabled else { continue }
                if field == .signature && !includeSignature { continue }
                if field == .logo || field == .signature {
                    guard let photo = field == .logo ? layout.logo?.first : layout.signature else { continue }
                    guard let image = UIImage(data: try SitePhotoStore.read(photo)), image.size.width > 0, image.size.height > 0 else { throw SiteDataError.invalid }
                    let output: UIImage
                    if field == .signature {
                        guard let cg=image.cgImage else { throw SiteDataError.invalid }
                        output=UIImage(cgImage:try SignatureRaster.whiteBackground(cg),scale:image.scale,orientation:image.imageOrientation)
                    } else { output=image }
                    let note = field == .signature ? SiteLabels.text(342, language) : ""
                    let noteHeight = note.isEmpty ? 0 : ceil((note as NSString).boundingRect(with: CGSize(width:columnWidth,height:1000), options:[.usesLineFragmentOrigin,.usesFontLeading], attributes:[.font:smallFont], context:nil).height)
                    items.append(Item(placement:placement,text:note,image:output,height:52+noteHeight+8))
                } else if let value = values[field], !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    let prefix = [.phone,.email,.businessID,.uiLanguage].contains(field) ? field.label(language,text:{SiteLabels.text($0,language)})+": " : ""
                    let text = prefix + value
                    let height = ceil((text as NSString).boundingRect(with: CGSize(width:columnWidth,height:10000), options:[.usesLineFragmentOrigin,.usesFontLeading], attributes:[.font:smallFont], context:nil).height)+6
                    items.append(Item(placement:placement,text:text,image:nil,height:height))
                }
            }
        }
        // Reserve maximum band heights on every page, including first/last-only fields.
        // This guarantees stable pagination without overlapping the body.
        func band(_ bottom: Bool) -> CGFloat {
            [false,true].map { right in
                items.filter { $0.placement.bottom == bottom && $0.placement.right == right }.reduce(CGFloat.zero) { $0+$1.height }
            }.max() ?? 0
        }
        let top = band(false), bottom = band(true)
        let rect = CGRect(x:36,y:54+top,width:page.width-72,height:page.height-102-top-bottom)
        guard rect.height >= 240 else { throw NSError(domain:"SitePDFLayout",code:1,userInfo:[NSLocalizedDescriptionKey:"PDF header/footer leave too little room for report content. Reduce text or enabled fields."]) }
        let text = NSAttributedString(string: report.lines.joined(separator: "\n"), attributes: [.font: pdfFont(11), .foregroundColor: UIColor.black])
        let setter = CTFramesetterCreateWithAttributedString(text as CFAttributedString)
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
                UIColor.white.setFill(); UIRectFill(page)
                UIColor.black.setFill()
                let style: [NSAttributedString.Key:Any] = [.font:pdfFont(10, bold: true),.foregroundColor:UIColor.darkGray]
                (("Tarkastus Site · "+report.title) as NSString).draw(in:CGRect(x:36,y:22,width:page.width-72,height:24),withAttributes:style)
                if layout.pageNumbers { ("\(index)/\(total)" as NSString).draw(at:CGPoint(x:36,y:page.height-28),withAttributes:style) }
                for isBottom in [false,true] {
                    for right in [false,true] {
                        let x = right ? page.width-36-columnWidth : 36
                        var y = isBottom ? rect.maxY+6 : 48
                        for item in items where item.placement.bottom == isBottom && item.placement.right == right && item.placement.pages.visible(index,total) {
                            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = right ? .right : .left
                            let attrs: [NSAttributedString.Key:Any] = [.font:smallFont,.foregroundColor:UIColor.black,.paragraphStyle:paragraph]
                            if let image=item.image {
                                let factor=min(columnWidth/image.size.width,52/image.size.height)
                                let w=image.size.width*factor,h=image.size.height*factor
                                image.draw(in:CGRect(x:right ? x+columnWidth-w : x,y:y,width:w,height:h))
                                if !item.text.isEmpty { (item.text as NSString).draw(with:CGRect(x:x,y:y+52,width:columnWidth,height:item.height-52),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs,context:nil) }
                            } else {
                                (item.text as NSString).draw(with:CGRect(x:x,y:y,width:columnWidth,height:item.height),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs,context:nil)
                            }
                            y += item.height
                        }
                    }
                }
            }
            for range in ranges {
                begin()
                let frame=CTFramesetterCreateFrame(setter,range,path,nil)
                let cg=context.cgContext
                cg.saveGState(); cg.textMatrix = .identity
                cg.setFillColor(UIColor.black.cgColor)
                cg.setTextDrawingMode(.fill)
                cg.translateBy(x:rect.minX,y:rect.maxY); cg.scaleBy(x:1,y:-1)
                CTFrameDraw(frame,cg); cg.restoreGState()
            }
            let grid = SitePDFLayout.grid(photoCount)
            let columns = grid.columns
            let cellW=rect.width/CGFloat(columns), cellH=(rect.height-32)/CGFloat(grid.rows)
            for (groupIndex,group) in report.photos.enumerated() {
                for start in stride(from:0,to:group.items.count,by:photoCount) {
                    begin()
                    (group.title as NSString).draw(in:CGRect(x:rect.minX,y:rect.minY,width:rect.width,height:28),withAttributes:[.font:pdfFont(11, bold: true),.foregroundColor:UIColor.black])
                    for i in start..<min(start+photoCount,group.items.count) {
                        do {
                            let photo=group.items[i]
                            let image = try SitePhotoMarkup.image(photo)
                            let pos=i-start
                            let box=CGRect(x:rect.minX+CGFloat(pos%columns)*cellW+5,y:rect.minY+32+CGFloat(pos/columns)*cellH+5,width:cellW-10,height:cellH-28)
                            guard box.width > 0, box.height > 0, image.size.width > 0, image.size.height > 0 else { throw SiteDataError.invalid }
                            let scale=min(box.width/image.size.width,box.height/image.size.height)
                            let size=CGSize(width:image.size.width*scale,height:image.size.height*scale)
                            let output: UIImage
                            if layout.photoQuality < 100 {
                                guard let compressed=image.jpegData(compressionQuality:CGFloat(layout.photoQuality)/100), let decoded=UIImage(data:compressed) else { throw SiteDataError.invalid }
                                output=decoded
                            } else { output=image }
                            output.draw(in:CGRect(x:box.midX-size.width/2,y:box.midY-size.height/2,width:size.width,height:size.height))
                            ("\(groupIndex+1).\(i+1)" as NSString).draw(at:CGPoint(x:box.minX,y:box.maxY+3),withAttributes:[.font:pdfFont(10),.foregroundColor:UIColor.black])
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
    @State private var includeSignature = false
    private var layout: SitePDFLayout { store.archive.profile.pdfLayout ?? SitePDFLayout() }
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
            if photos { Picker(t(33),selection:$photoCount) { ForEach(SitePDFLayout.photoCounts,id:\.self) { Text(String($0)).tag($0) } } }
            Toggle(t(321),isOn:$profile)
            if profile && layout.placement(.signature).enabled && layout.signature != nil {
                Toggle(t(335),isOn:$includeSignature)
                Text(t(342)).font(.caption)
            }
            Text(t(232)).font(.caption)
            Button(t(37)) {
                do {
                    let report=try SiteReportBuilder.build(kind,archive:store.archive,projectID:projectID,language:pdfLanguage,currency:currency,
                        from:kind == .diary || kind == .time ? from : "",to:kind == .diary || kind == .time ? to : "",includePhotos:photos,includeProfile:false) { SiteLabels.text($0,pdfLanguage) }
                    let data=try SiteReportPDF.render(report,a3:a3,photoCount:photoCount,profile:store.archive.profile,layout:layout,language:pdfLanguage,uiLanguage:language,includeDetails:profile,includeSignature:profile && includeSignature)
                    preview=SiteReportPreviewData(data:data,title:report.title)
                } catch { store.error=error.localizedDescription }
            }.disabled(!store.available || pdfLanguage.isEmpty || currency.isEmpty)
        }.navigationTitle(t(37))
            .onAppear {
                if pdfLanguage.isEmpty { photoCount=layout.photoCount; pdfLanguage=SiteLabels.languages.contains(store.archive.profile.documentLanguage) ? store.archive.profile.documentLanguage : language }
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
    @EnvironmentObject private var premium:SitePremium
    @EnvironmentObject private var network:SiteNetwork
    @EnvironmentObject private var ads:SiteAds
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
            let title=SiteDocumentStore.reportName(site:project.name,detail:project.street,title:value.title,date:SiteDate.key(Date()))
            let doc=try SiteDocumentStore.persist(value.data,title:title,project:projectID,kind:.report,pages:pdf.pageCount)
            if store.update({$0.saveDocument(doc)}) { saved=try SiteDocumentStore.shareURL(doc); ads.recordExport(premium:premium,network:network) }
        } catch { store.error=error.localizedDescription }
    }
}
