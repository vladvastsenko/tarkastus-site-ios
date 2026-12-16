import SwiftUI
import GoogleSignIn
import PDFKit
import UIKit

enum SiteDriveConfig {
    static var clientID:String? {
        guard let id=Bundle.main.object(forInfoDictionaryKey:"GIDClientID") as? String,
              id.range(of:#"^[0-9]+-[A-Za-z0-9]+\.apps\.googleusercontent\.com$"#,options:.regularExpression) != nil else{return nil}
        let scheme=id.components(separatedBy:".").reversed().joined(separator:".")
        let types=Bundle.main.object(forInfoDictionaryKey:"CFBundleURLTypes") as? [[String:Any]] ?? []
        guard types.contains(where:{($0["CFBundleURLSchemes"] as? [String])?.contains(scheme)==true}) else{return nil}
        return id
    }
}
struct SiteDriveView: View {
    @EnvironmentObject private var store:SiteStore
    @EnvironmentObject private var premium:SitePremium
    @AppStorage("siteDriveBinding") private var binding=Data()
    @State private var email=""
    @State private var input=""
    @State private var folders:[DriveItem]=[]
    @State private var entries:[DriveItem]=[]
    @State private var rootID=""
    @State private var currentID=""
    @State private var notice=""
    @State private var busy=false
    @State private var selected:UUID?
    @State private var confirming=false
    @State private var preview:SiteDrivePreview?
    private let scope="https://www.googleapis.com/auth/drive"
    private var bound:SiteDriveBinding? {try? JSONDecoder().decode(SiteDriveBinding.self,from:binding)}
    private var reports:[SiteDocument] {(store.archive.documents ?? []).filter{$0.kind == .report}}
    private var enabled:Bool {premium.canUseDrive && SiteDriveConfig.clientID != nil}
    var body:some View {
        Form {
            Section("Google Drive") {
                if premium.canUseDrive {
                    Link("Open Google Drive",destination:URL(string:"https://drive.google.com/drive/my-drive")!)
                }
                if !premium.hasPremium {NavigationLink("Premium"){SitePremiumView()}}
                else if !enabled {Text("A separate Site iOS OAuth client is required. Production connection is disabled.").font(.caption)}
                else { connection }
            }
            if enabled && !email.isEmpty && bound != nil {
                shared
                Section("Save PDF to shared folder") {
                    Picker("PDF",selection:$selected){
                        Text("—").tag(UUID?.none)
                        ForEach(reports){Text($0.title).tag(Optional($0.id))}
                    }
                    Button("Save PDF"){confirming=true}.disabled(selected==nil || !store.available)
                    Text("Only the selected saved PDF is sent. No editable records or personal backups are shared.").font(.caption)
                }
            }
            if premium.canUseLocalBackups {
                NavigationLink(SiteLabels.text(371, UserDefaults.standard.string(forKey:"siteLanguage") ?? "en")) {
                    SiteBackupView(driveClient: enabled && !email.isEmpty ? { try await client() } : nil)
                }.accessibilityIdentifier("drive-personal-backups")
            }
            if busy {ProgressView()}
            if !notice.isEmpty {Text(notice).font(.caption)}
        }.navigationTitle("Google Drive").disabled(busy)
            .confirmationDialog("Save selected PDF to the shared folder?",isPresented:$confirming){Button("Save PDF"){upload()}}
            .sheet(item:$preview){item in
                NavigationStack {
                    VStack {
                        SitePDFCanvas(document:item.pdf,marks:[],marking:false,onMark:{_,_,_ in})
                        ShareLink(item:item.url)
                    }.navigationTitle(item.name)
                }
            }
            .task {
                if enabled,let user=GIDSignIn.sharedInstance.currentUser,let identity=user.userID,bound==nil || bound?.identity==identity {email=user.profile?.email ?? identity}
            }
    }
    private var connection:some View {
        Group {
            Button("Connect Google Drive"){connect()}
            if !email.isEmpty {
                Text(email)
                Button("Disconnect",role:.destructive){
                    GIDSignIn.sharedInstance.signOut();email="";folders=[];entries=[];rootID="";currentID=""
                }
                if let bound {Text(bound.name).font(.headline)}
                else {
                    Button("Choose shared folder"){loadFolders()}
                    ForEach(folders,id:\.id){f in Button(f.name){input=f.id}}
                    TextField("Shared folder link or ID",text:$input).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Confirm folder"){choose()}.disabled(input.isEmpty)
                }
            }
        }
    }
    private var shared:some View {
        Section("Open shared PDFs") {
            Button("Open shared PDFs"){openRoot()}
            if currentID != rootID && !rootID.isEmpty {Button("Back to shared root"){browse(rootID)}}
            ForEach(entries,id:\.id){item in
                Button {
                    if item.mimeType=="application/vnd.google-apps.folder"{browse(item.id)}
                    else {open(item)}
                } label:{Label(item.name,systemImage:item.mimeType=="application/vnd.google-apps.folder" ? "folder":"doc.richtext")}
            }
        }
    }
    private func run(_ operation:@escaping ()async throws->Void) {
        guard !busy else{return};busy=true;notice=""
        Task {defer{busy=false};do{try await operation()}catch{notice=error.localizedDescription}}
    }
    private func connect(){
        run {
            guard self.enabled,let id=SiteDriveConfig.clientID,
                  let window=UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).filter({$0.activationState == .foregroundActive}).flatMap({$0.windows}).first(where:{$0.isKeyWindow}),
                  var presenter=window.rootViewController else{throw DriveError.invalidResponse}
            while let next=presenter.presentedViewController{presenter=next}
            GIDSignIn.sharedInstance.configuration=GIDConfiguration(clientID:id)
            let result=try await GIDSignIn.sharedInstance.signIn(withPresenting:presenter,hint:nil,additionalScopes:[scope])
            guard let identity=result.user.userID,result.user.grantedScopes?.contains(scope)==true else{throw DriveError.invalidResponse}
            if !binding.isEmpty && bound?.identity != identity {GIDSignIn.sharedInstance.signOut();email="";throw DriveError.invalidName}
            email=result.user.profile?.email ?? identity
        }
    }
    private func client()async throws->(DriveClient,String){
        guard enabled,let user=GIDSignIn.sharedInstance.currentUser,user.grantedScopes?.contains(scope)==true else{throw DriveError.invalidResponse}
        let refreshed=try await user.refreshTokensIfNeeded()
        guard let identity=refreshed.userID,!identity.isEmpty,binding.isEmpty || bound?.identity==identity else{throw DriveError.invalidName}
        return (DriveClient(accessToken:refreshed.accessToken.tokenString),identity)
    }
    private func loadFolders(){
        run {let(c,_)=try await client()
            let shared=try await c.sharedFolders()
            let owned=try await c.children(of:"root")
            let all=shared+owned
            var seen=Set<String>()
            folders=all.filter{$0.mimeType=="application/vnd.google-apps.folder" && SiteDrivePolicy.folder($0.name) && seen.insert($0.id).inserted}
        }
    }
    private func choose(){
        run {
            guard binding.isEmpty else{throw DriveError.invalidName}
            let(c,identity)=try await client()
            let f=try await c.writableCompanyFolder(SiteDrivePolicy.folderID(input))
            try await c.excludePrivateBackupFolder(f.id)
            guard enabled else{throw DriveError.invalidResponse}
            binding=try JSONEncoder().encode(SiteDriveBinding(identity:identity,folder:f.id,name:f.name))
        }
    }
    private func sharedRoot(_ c:DriveClient,create:Bool)async throws->String? {
        guard let b=bound else{throw DriveError.invalidName}
        _=try await c.writableCompanyFolder(b.folder)
        try await c.excludePrivateBackupFolder(b.folder)
        let items=try await c.children(of:b.folder).filter{$0.name==SiteDrivePolicy.rootName}
        guard items.count<=1 else{throw DriveError.ambiguousName}
        if let item=items.first {
            guard item.mimeType=="application/vnd.google-apps.folder" else{throw DriveError.invalidName}
            return item.id
        }
        return create ? try await c.ensureFolder(name:SiteDrivePolicy.rootName,parent:b.folder):nil
    }
    private func visible(_ items:[DriveItem])->[DriveItem]{
        items.filter{($0.mimeType=="application/vnd.google-apps.folder" && SiteDrivePolicy.folder($0.name)) || ($0.mimeType=="application/pdf" && SiteDrivePolicy.isPDF($0.name))}.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
    }
    private func openRoot(){
        run {
            let(c,_)=try await client()
            guard let id=try await sharedRoot(c,create:false) else{entries=[];notice="No shared PDFs yet.";return}
            rootID=id;currentID=id;entries=visible(try await c.children(of:id))
        }
    }
    private func browse(_ id:String){
        run {
            let(c,_)=try await client()
            guard let root=try await sharedRoot(c,create:false),root==rootID else{throw DriveError.invalidName}
            guard id==root || entries.contains(where:{$0.id==id && $0.mimeType=="application/vnd.google-apps.folder"}) else{throw DriveError.invalidName}
            if id != root {
                let parents=try await c.children(of:currentID)
                guard parents.contains(where:{$0.id==id && $0.mimeType=="application/vnd.google-apps.folder" && SiteDrivePolicy.folder($0.name)}) else{throw DriveError.invalidName}
            }
            currentID=id;entries=visible(try await c.children(of:id))
        }
    }
    private func open(_ item:DriveItem){
        run {
            let(c,_)=try await client()
            guard try await sharedRoot(c,create:false)==rootID,
                  (try await c.children(of:currentID)).contains(where:{$0.id==item.id && $0.mimeType=="application/pdf" && SiteDrivePolicy.isPDF($0.name)}) else{throw DriveError.invalidName}
            let data=try await c.download(id:item.id)
            guard enabled,let pdf=PDFDocument(data:data),!pdf.isLocked,(1...2000).contains(pdf.pageCount) else{throw DriveError.invalidResponse}
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let url=dir.appendingPathComponent(SiteDocumentStore.safeName((item.name as NSString).deletingPathExtension)+".pdf")
            try data.write(to:url,options:.withoutOverwriting)
            preview=SiteDrivePreview(name:item.name,pdf:pdf,url:url)
        }
    }
    private func upload(){
        run {
            guard let doc=reports.first(where:{$0.id==selected}),let project=store.archive.projects.first(where:{$0.id==doc.projectID}),
                  let customer=store.archive.clients.first(where:{$0.id==project.clientID}) else{throw SiteDataError.invalid}
            let url=try SiteDocumentStore.verifiedURL(doc)
            let data=try SiteDocumentStore.checkedData(url)
            guard let pdf=PDFDocument(data:data),!pdf.isLocked,pdf.pageCount==doc.pageCount else{throw SiteDataError.invalid}
            let(c,_)=try await client()
            guard let root=try await sharedRoot(c,create:true) else{throw DriveError.invalidResponse}
            let parent=try await c.ensureFolder(name:SiteDrivePolicy.objectFolder(client:customer.name,project:project.name),parent:root)
            let name=SiteDrivePolicy.fileName(doc.title,id:doc.id)
            let existing=try await c.children(of:parent).filter{$0.name==name}
            if let one=existing.first {
                guard existing.count==1,one.mimeType=="application/pdf",SitePhotoStore.hash(try await c.download(id:one.id))==doc.digest else{throw DriveError.ambiguousName}
                notice="PDF already saved.";return
            }
            guard enabled else{throw DriveError.invalidResponse}
            let pending="tarkastus-pending-"+UUID().uuidString
            let id=try await c.upload(name:pending,parent:parent,data:data,mimeType:"application/pdf")
            guard SitePhotoStore.hash(try await c.download(id:id))==doc.digest,enabled else{throw DriveError.invalidResponse}
            try await c.publishStagedPDF(id:id,parent:parent,pendingName:pending,finalName:name)
            notice="PDF saved and verified."
        }
    }
}
private struct SiteDrivePreview:Identifiable {
    let id=UUID()
    let name:String
    let pdf:PDFDocument
    let url:URL
}
