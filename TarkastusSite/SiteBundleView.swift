import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct SiteBundleView: View {
    @EnvironmentObject private var store: SiteStore
    @EnvironmentObject private var premium: SitePremium
    @EnvironmentObject private var network: SiteNetwork
    @EnvironmentObject private var ads: SiteAds
    @AppStorage("siteLanguage") private var language = "en"
    let projectID: UUID
    @State private var internalArchive = false
    @State private var pdfLanguage = ""
    @State private var selected = Set<String>()
    @State private var photos = true
    @State private var confirm = false
    @State private var exporting = false
    @State private var archiveFile: SiteBundleFile?
    @State private var notice = false
    private func t(_ k:Int)->String { SiteLabels.text(k,language) }
    private var choices: [SiteBundlePolicy.Choice] { SiteBundlePolicy.choices(store.archive,project:projectID,internalArchive:internalArchive) }
    private var documents: [SiteDocument] { internalArchive ? (store.archive.documents ?? []).filter{$0.projectID==projectID} : [] }
    private var allKeys: Set<String> { Set(choices.map(\.id) + documents.map{"pdf-"+$0.id.uuidString}) }
    var body: some View {
        Form {
            Picker(t(66),selection:$internalArchive) { Text(t(230)).tag(false); Text(t(231)).tag(true) }
            Picker(t(23),selection:$pdfLanguage) { ForEach(SiteLabels.languages,id:\.self) { Text(SiteLabels.languageName($0)).tag($0) } }
            Toggle(t(33),isOn:$photos)
            Text(t(232)).font(.caption)
            HStack {
                Button(t(233)) { selected=allKeys }.disabled(allKeys.count>200)
                Spacer()
                Button(t(236)) { selected=[] }
            }.buttonStyle(.borderless)
            ForEach(choices) { choice in
                Toggle(choice.kind.title(language:language,label:t) + (choice.recordTitle.isEmpty ? "" : " · "+choice.recordTitle) + ([.finance,.estimates,.purchases].contains(choice.kind) ? " · "+choice.currency : ""),
                       isOn:selection(choice.id))
            }
            ForEach(documents) { doc in
                Toggle(doc.title,isOn:selection("pdf-"+doc.id.uuidString))
            }
            Button(t(234)) { confirm=true }
                .disabled(!store.available || selected.isEmpty || selected.count>200 || !selected.isSubset(of:allKeys) || pdfLanguage.isEmpty)
            if notice { Text(t(235)).foregroundStyle(.secondary) }
        }
        .navigationTitle(t(229))
        .onAppear { if pdfLanguage.isEmpty { pdfLanguage=SiteLabels.languages.contains(store.archive.profile.documentLanguage) ? store.archive.profile.documentLanguage : language } }
        .onChange(of:internalArchive) { _ in selected=[];notice=false }
        .confirmationDialog(t(232),isPresented:$confirm,titleVisibility:.visible) {
            Button(t(234)) { generate() }
            Button(t(15),role:.cancel) {}
        }
        .fileExporter(isPresented:$exporting,document:archiveFile,contentType:.zip,defaultFilename:SiteDocumentStore.safeName((store.archive.projects.first{$0.id==projectID}?.name ?? "TarkastusSite")+"_"+SiteDate.key(Date()))) { result in
            if case .success = result { notice=true;ads.recordExport(premium:premium,network:network) }
            if case .failure(let error) = result { store.error=error.localizedDescription }
            archiveFile=nil
        }
    }
    private func selection(_ key:String)->Binding<Bool> {
        Binding(get:{selected.contains(key)},set:{ if $0 {selected.insert(key)} else {selected.remove(key)} })
    }
    private func generate() {
        do {
            guard store.available,!selected.isEmpty,selected.count<=200,selected.isSubset(of:allKeys),
                  let project=store.archive.projects.first(where:{$0.id==projectID}) else {throw SiteDataError.invalid}
            let snapshot=store.archive
            let layout=snapshot.profile.pdfLayout ?? SitePDFLayout()
            func label(_ key:Int)->String {SiteLabels.text(key,pdfLanguage)}
            var entries:[(String,Data)]=[]
            var indexLines=[label(229),label(internalArchive ? 231 : 230),project.name,project.street+" "+project.city,SiteDate.key(Date()),label(237)]
            var used=0
            func append(_ kind:String,_ title:String,_ bytes:Data) throws {
                guard let pdf=PDFDocument(data:bytes),!pdf.isLocked,pdf.pageCount>0,bytes.count<=60*1024*1024-used else {throw SiteDataError.invalid}
                used+=bytes.count
                let name=String(format:"%03d",entries.count+1)+"-"+kind+".pdf"
                entries.append((name,bytes));indexLines.append(name+" — "+title+" · "+String(bytes.count)+" B")
            }
            for choice in choices where selected.contains(choice.id) {
                let report=try SiteBundlePolicy.report(choice,archive:snapshot,project:projectID,internalArchive:internalArchive,language:pdfLanguage,photos:photos,label:label)
                let bytes=try SiteReportPDF.render(report,a3:false,photoCount:layout.photoCount,layout:layout,language:pdfLanguage)
                try append(choice.kind.rawValue,report.title+(choice.recordTitle.isEmpty ? "" : " · "+choice.recordTitle),bytes)
            }
            for document in documents where selected.contains("pdf-"+document.id.uuidString) {
                let bytes=try SitePDF.marked(document)
                try append(document.kind.rawValue,document.title,bytes)
            }
            guard entries.count==selected.count else {throw SiteDataError.invalid}
            let cover=try SiteReportPDF.render(SiteReportContent(title:label(237),lines:indexLines),a3:false,photoCount:layout.photoCount,language:pdfLanguage)
            entries.insert(("00-index.pdf",cover),at:0)
            let checksums=entries.map{SitePhotoStore.hash($0.1)+"  "+$0.0}.joined(separator:"\n")+"\n"
            entries.append(("SHA256SUMS.txt",Data(checksums.utf8)))
            archiveFile=SiteBundleFile(data:try SiteXLSX.zipData(entries));notice=false;exporting=true
        } catch {store.error=error.localizedDescription}
    }
}
private struct SiteBundleFile: FileDocument {
    static var readableContentTypes:[UTType] { [.zip] }
    let data:Data
    init(data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws {
        guard let data=configuration.file.regularFileContents else {throw SiteDataError.invalid}
        self.data=data
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {FileWrapper(regularFileWithContents:data)}
}
