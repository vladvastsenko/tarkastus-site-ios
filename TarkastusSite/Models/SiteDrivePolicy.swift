import Foundation
enum SiteDrivePolicy {
    static let rootName = "Tarkastus_PDF"
    static func isPDF(_ name:String)->Bool {
        let n=name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return name == name.trimmingCharacters(in:.whitespacesAndNewlines) && n.count > 4 && !n.hasPrefix(".") && !n.hasPrefix("tarkastus-pending-") && !n.hasPrefix("tarkastus-pdf-upload-") && !n.hasPrefix("draft-") &&
            !name.contains("/") && !name.contains("\\") && name.rangeOfCharacter(from:.controlCharacters)==nil &&
            n.hasSuffix(".pdf")
    }
    static func folder(_ name:String)->Bool {
        let n=name.lowercased()
        return !n.isEmpty && !n.hasPrefix(".") && !n.hasPrefix("_") && !n.hasSuffix("_sync") &&
            !n.hasSuffix("_backup") && !n.hasSuffix("_backups") && !n.contains("private") &&
            !name.contains("/") && !name.contains("\\")
    }
    static func component(_ raw:String)->String {
        let cleaned=raw.precomposedStringWithCanonicalMapping.components(separatedBy:CharacterSet(charactersIn:"/\\").union(.controlCharacters)).joined(separator:"_")
        return String(cleaned.split(whereSeparator:\.isWhitespace).joined(separator:" ").prefix(70)).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func objectFolder(client:String,project:String)throws->String {
        let c=component(client),p=component(project)
        guard !c.isEmpty,!p.isEmpty,c != ".",p != ".",c != "..",p != ".." else {throw SiteDataError.invalid}
        return c+" — "+p
    }
    static func fileName(_ title:String,id:UUID)->String {
        let stem=SiteDocumentStore.safeName(title)
        return "Site-"+String(stem.prefix(100))+"-"+String(id.uuidString.replacingOccurrences(of:"-",with:"").lowercased().prefix(16))+".pdf"
    }
    static func folderID(_ input:String)throws->String {
        let trimmed=input.trimmingCharacters(in:.whitespacesAndNewlines)
        let id:String
        if let url=URL(string:trimmed),url.scheme=="https",url.host=="drive.google.com",
           let index=url.pathComponents.firstIndex(of:"folders"),url.pathComponents.count>index+1 {
            id=url.pathComponents[index+1]
        } else { id=trimmed }
        guard id != "root",id.range(of:"^[A-Za-z0-9_-]{1,200}$",options:.regularExpression) != nil else {throw SiteDataError.invalid}
        return id
    }
}
struct SiteDriveBinding: Codable, Equatable {
    let identity:String
    let folder:String
    let name:String
}
