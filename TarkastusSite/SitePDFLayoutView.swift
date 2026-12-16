import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SitePDFLayoutView: View {
    @AppStorage("siteLanguage") private var language = "en"
    @Binding var layout: SitePDFLayout
    @State private var signing = false
    @State private var importingSignature = false
    @State private var error: String?
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    private func local(_ en: String, _ fi: String, _ ru: String) -> String { language == "fi" ? fi : language == "ru" ? ru : en }
    private func binding(_ field: SitePDFField) -> Binding<SitePDFPlacement> {
        Binding(get: { layout.placement(field) }, set: { layout.placements[field] = $0 })
    }
    var body: some View {
        Form {
            Section(t(333)) {
                TextField(t(337), text: $layout.header, axis: .vertical).accessibilityIdentifier("pdf-layout-header")
                TextField(t(338), text: $layout.footer, axis: .vertical)
                SitePhotoField(photos: Binding(get: { layout.logo }, set: { layout.logo = $0.map { Array($0.suffix(1)) } }), label: 336)
                if let signature = layout.signature, let data = try? SitePhotoStore.read(signature), let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 90)
                }
                Button(t(341)) { signing = true }
                Button { importingSignature = true } label: { Label("PNG",systemImage:"doc.badge.plus") }
                Text(t(342)).font(.caption)
            }
            ForEach(SitePDFField.allCases, id: \.self) { field in
                SitePlacementEditor(title: field.label(language,text:t), placement: binding(field))
            }
            Section(t(33)) {
                Picker(t(33), selection: $layout.photoCount) { ForEach(SitePDFLayout.photoCounts, id: \.self) { Text(String($0)).tag($0) } }
                Picker(local("Photo quality","Kuvien laatu","Качество фото"), selection: $layout.photoQuality) {
                    ForEach([50,70,85,100], id: \.self) { Text("\($0)%").tag($0) }
                }
                Toggle(local("Page numbers","Sivunumerot","Номера страниц"),isOn:$layout.pageNumbers)
            }
        }.navigationTitle(t(333))
            .sheet(isPresented:$signing) {
                SiteSignaturePad { image in
                    signing = false
                    if let image, let data=image.pngData() {
                        do { layout.signature = try SitePhotoStore.write(SignatureRaster.normalizedPNG(data), png: true) }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
            .fileImporter(isPresented:$importingSignature,allowedContentTypes:[.png]) { result in
                do {
                    let url=try result.get()
                    let scoped=url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let data=try SiteDocumentStore.checkedData(url,max:20*1024*1024)
                    layout.signature=try SitePhotoStore.write(SignatureRaster.normalizedPNG(data),png:true)
                } catch { self.error=error.localizedDescription }
            }
            .alert(t(19),isPresented:Binding(get:{error != nil},set:{if !$0 {error=nil}})) { Button("OK"){error=nil} } message:{Text(error ?? "")}
    }
}
private struct SitePlacementEditor: View {
    @AppStorage("siteLanguage") private var language="en"
    let title: String
    @Binding var placement: SitePDFPlacement
    private func local(_ en:String,_ fi:String,_ ru:String)->String { language=="fi" ? fi : language=="ru" ? ru : en }
    var body: some View {
        Section(title) {
            Toggle(SiteLabels.text(339,language),isOn:$placement.enabled)
            if placement.enabled {
                Toggle(local("Right","Oikealla","Справа"),isOn:$placement.right)
                Toggle(local("Bottom","Alhaalla","Снизу"),isOn:$placement.bottom)
                Picker(local("Pages","Sivut","Страницы"),selection:$placement.pages) {
                    Text(local("All","Kaikki","Все")).tag(SitePDFPages.all)
                    Text(local("First","Ensimmäinen","Первая")).tag(SitePDFPages.first)
                    Text(local("Last","Viimeinen","Последняя")).tag(SitePDFPages.last)
                }
            }
        }
    }
}
private struct SiteSignaturePad: View {
    @AppStorage("siteLanguage") private var language="en"
    let finish:(UIImage?)->Void
    @State private var strokes:[[CGPoint]]=[]
    @State private var current:[CGPoint]=[]
    var body:some View {
        NavigationStack {
            VStack {
                GeometryReader { geo in
                    Canvas { context,size in
                        for stroke in strokes+[current] {
                            guard let first=stroke.first else {continue}
                            var path=Path();path.move(to:CGPoint(x:first.x*size.width,y:first.y*size.height))
                            for p in stroke.dropFirst(){path.addLine(to:CGPoint(x:p.x*size.width,y:p.y*size.height))}
                            context.stroke(path,with:.color(.black),style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
                        }
                    }.background(.white).gesture(DragGesture(minimumDistance:0).onChanged{v in
                        guard geo.size.width>0,geo.size.height>0 else{return}
                        current.append(CGPoint(x:min(1,max(0,v.location.x/geo.size.width)),y:min(1,max(0,v.location.y/geo.size.height))))
                    }.onEnded{_ in if current.count>1 {strokes.append(current)};current=[]})
                }.frame(height:220)
                Button(SiteLabels.text(236,language)){strokes=[];current=[]}
            }.padding().navigationTitle(SiteLabels.text(341,language))
                .toolbar {
                    ToolbarItem(placement:.cancellationAction){Button(SiteLabels.text(15,language)){finish(nil)}}
                    ToolbarItem(placement:.confirmationAction){Button(SiteLabels.text(14,language)){save()}.disabled(strokes.isEmpty)}
                }
        }
    }
    private func save(){
        let size=CGSize(width:1000,height:400)
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
        let image=UIGraphicsImageRenderer(size:size,format:format).image{ctx in
            ctx.cgContext.clear(CGRect(origin:.zero,size:size))
            let cg=ctx.cgContext;cg.setStrokeColor(UIColor.black.cgColor);cg.setLineWidth(4);cg.setLineCap(.round);cg.setLineJoin(.round)
            for s in strokes {guard let first=s.first else{continue};cg.beginPath();cg.move(to:CGPoint(x:first.x*size.width,y:first.y*size.height))
                for p in s.dropFirst(){cg.addLine(to:CGPoint(x:p.x*size.width,y:p.y*size.height))};cg.strokePath()}
        }
        finish(image)
    }
}
