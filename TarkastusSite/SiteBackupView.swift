import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import UIKit

struct SiteBackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents, data.count<=SiteBackup.maxBytes else { throw SiteDataError.invalid }
        self.data=data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
struct SiteBackupView: View {
    @EnvironmentObject private var store: SiteStore
    @EnvironmentObject private var premium: SitePremium
    @AppStorage("siteLanguage") private var language="en"
    @AppStorage("siteDriveBinding") private var binding=Data()
    let driveClient: (() async throws -> (DriveClient,String))?
    @State private var document=SiteBackupFile()
    @State private var exporting=false
    @State private var importing=false
    @State private var confirming=false
    @State private var uploading=false
    @State private var pending:Data?
    @State private var busy=false
    @State private var notice=""
    @State private var backups:[DriveItem]=[]
    @State private var selected=""
    private var bound:SiteDriveBinding? {try? JSONDecoder().decode(SiteDriveBinding.self,from:binding)}
    private var allowed:Bool {premium.canUseLocalBackups && store.available}
    private var canRestore:Bool {allowed && SiteBackup.empty(store.archive)}
    private var driveAllowed:Bool {premium.canUseDrive && driveClient != nil}
    private func local(_ en:String,_ fi:String,_ ru:String)->String { language=="fi" ? fi : language=="ru" ? ru : en }
    var body:some View {
        Form {
            Section(local("Personal backups","Henkilökohtaiset varmuuskopiot","Личные резервные копии")) {
                Text(local("Contains all saved records, photos, PDFs and personal settings. Not encrypted. Keep private. Maximum backup file: 100 MiB. Finish active shifts before backup.","Sisältää tallennetut tiedot, kuvat, PDF-tiedostot ja henkilökohtaiset asetukset. Ei salattu. Säilytä yksityisesti. Enintään 100 MiB. Päätä aktiiviset työvuorot ensin.","Все сохранённые записи, фото, PDF и персональные настройки. Без шифрования. Храните конфиденциально. До 100 МиБ на файл. Завершите активные смены перед копированием.")).font(.caption)
                if !premium.hasPremium {NavigationLink("Premium"){SitePremiumView()}}
                Button(local("Export local backup","Vie varmuuskopio","Сохранить локальную копию")){
                    perform {document=SiteBackupFile(data:try payload());exporting=true}
                }.disabled(!allowed)
                Button(local("Restore local backup","Palauta varmuuskopio","Восстановить локальную копию")){importing=true}.disabled(!canRestore)
                Text(local("Restore requires an empty records archive. Existing records are never replaced. iOS backups are not Android database imports.","Palautus vaatii tyhjän tietovaraston. Olemassa olevia tietoja ei korvata. iOS-varmuuskopio ei ole Android-tietokantatuonti.","Восстановление только в пустой архив. Существующие записи не заменяются. Копии iOS не импортируют базу Android.")).font(.caption)
            }
            if driveAllowed {
                Section("Google Drive · TarkastusSite_Private_iOS") {
                    Button(local("Save private backup to Drive","Tallenna yksityinen kopio Driveen","Сохранить личную копию на Drive")){uploading=true}.disabled(!allowed)
                    Button(local("List backups","Näytä varmuuskopiot","Список копий")){load()}.disabled(!allowed)
                    Picker(local("Backup","Varmuuskopio","Резервная копия"),selection:$selected){
                        Text("—").tag("")
                        ForEach(backups,id:\.id){Text($0.name).tag($0.id)}
                    }
                    Button(local("Restore selected backup","Palauta valittu kopio","Восстановить выбранную копию")){download()}.disabled(!canRestore || selected.isEmpty)
                }
            }
            if busy {ProgressView()}
            if !notice.isEmpty {Text(notice).font(.caption)}
        }.navigationTitle(local("Personal backups","Varmuuskopiot","Резервные копии")).disabled(busy)
            .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"TarkastusSite-iOS-"+UUID().uuidString){result in
                switch result {case .success:notice=local("Backup saved","Kopio tallennettu","Копия сохранена");case .failure(let e):notice=e.localizedDescription}
                document=SiteBackupFile()
            }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){result in
                perform {
                    guard canRestore else{throw SiteDataError.invalid}
                    let url=try result.get()
                    let scoped=url.startAccessingSecurityScopedResource()
                    defer{if scoped{url.stopAccessingSecurityScopedResource()}}
                    try prepare(SiteDocumentStore.checkedData(url,max:SiteBackup.maxBytes))
                }
            }
            .confirmationDialog(local("Restore into empty archive?","Palautetaanko tyhjään tietovarastoon?","Восстановить в пустой архив?"),isPresented:$confirming){
                Button(local("Restore","Palauta","Восстановить"),role:.destructive){
                    perform {
                        guard canRestore,let bytes=pending else{throw SiteDataError.invalid}
                        defer{pending=nil}
                        guard store.restoreBackup(bytes) else{throw SiteDataError.invalid}
                        notice=local("Restored","Palautettu","Восстановлено")
                    }
                }
                Button(SiteLabels.text(15,language),role:.cancel){pending=nil}
            }
            .confirmationDialog(local("Upload unencrypted private backup?","Lähetetäänkö salaamaton yksityinen kopio?","Загрузить личную копию без шифрования?"),isPresented:$uploading){Button(local("Save backup","Tallenna kopio","Сохранить копию")){upload()}}
    }
    private func perform(_ action:()throws->Void){do{try action()}catch{notice=error.localizedDescription}}
    private func run(_ action:@escaping ()async throws->Void){
        guard !busy else{return};busy=true;notice=""
        Task {defer{busy=false};do{try await action()}catch{notice=error.localizedDescription}}
    }
    private func payload()throws->Data{
        guard allowed else{throw SiteDataError.invalid}
        return try SiteBackup.create(archive:store.archive,language:language)
    }
    private func prepare(_ bytes:Data)throws{
        guard canRestore else{throw SiteDataError.invalid}
        let (backup,archive)=try SiteBackup.read(bytes)
        let entries=Dictionary(uniqueKeysWithValues:backup.attachments.map{($0.path,$0.data)})
        for doc in archive.documents ?? [] {
            guard let data=entries["pdf/"+doc.fileName],let pdf=PDFDocument(data:data),!pdf.isLocked,pdf.pageCount==doc.pageCount else{throw SiteDataError.invalid}
        }
        for (path,data) in entries where path.hasPrefix("photos/") {
            guard UIImage(data:data) != nil else{throw SiteDataError.invalid}
        }
        pending=bytes;confirming=true
    }
    private func upload(){
        run {
            guard driveAllowed,let client=driveClient else{throw SiteDataError.invalid}
            let bytes=try payload()
            let(c,_)=try await client()
            let folder=try await c.privateBackupFolder(excluding:bound?.folder ?? "")
            try await c.validatePrivateFolder(folder,excluding:bound?.folder ?? "")
            guard driveAllowed else{throw SiteDataError.invalid}
            let name="TarkastusSite-iOS-"+UUID().uuidString+".json"
            let id=try await c.upload(name:name,parent:folder,data:bytes,mimeType:"application/json")
            try await c.validatePrivateBackupFile(id,in:folder)
            let verified=try await c.download(id:id)
            guard SitePhotoStore.hash(verified)==SitePhotoStore.hash(bytes) else{throw SiteDataError.invalid}
            notice=local("Backup saved and verified","Kopio tallennettu ja tarkistettu","Копия сохранена и проверена")
        }
    }
    private func load(){
        run {
            guard driveAllowed,let client=driveClient else{throw SiteDataError.invalid}
            let(c,_)=try await client()
            let folder=try await c.privateBackupFolder(excluding:bound?.folder ?? "")
            backups=try await c.children(of:folder).filter{$0.mimeType=="application/json" && $0.name.hasPrefix("TarkastusSite-iOS-") && $0.name.hasSuffix(".json")}
            selected=""
        }
    }
    private func download(){
        run {
            guard canRestore,driveAllowed,let client=driveClient,backups.contains(where:{$0.id==selected}) else{throw SiteDataError.invalid}
            let(c,_)=try await client()
            let folder=try await c.privateBackupFolder(excluding:bound?.folder ?? "")
            try await c.validatePrivateBackupFile(selected,in:folder)
            let bytes=try await c.download(id:selected)
            guard driveAllowed else{throw SiteDataError.invalid}
            try prepare(bytes)
        }
    }
}
