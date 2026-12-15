import Foundation
@main struct SiteTests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("archive.json")
        var state = try SiteArchive.read(from: file)
        var client = SiteClient(); client.name = "Client"
        SiteArchive.upsert(client, in: &state.clients)
        var project = SiteProject(clientID: client.id); project.name = "Project"
        SiteArchive.upsert(project, in: &state.projects)
        var entry = SiteDiary(projectID: project.id); entry.workerCount = 0
        SiteArchive.upsert(entry, in: &state.diary)
        var event = SiteEvent(); event.title = "Meeting"; event.date = "2026-12-15"
        SiteArchive.upsert(event, in: &state.events)
        try state.write(to: file)
        let restored = try SiteArchive.read(from: file)
        precondition(restored == state && restored.projects[0].clientID == client.id)
        precondition(restored.diary[0].workerCount == 0)
        precondition(restored.events(on: "2026-12-15").count == 1 && restored.events(on: "2026-12-16").isEmpty)
        precondition(!SiteDate.valid("2026-02-29") && SiteDate.valid("2028-02-29"))
        do { try state.removeClient(client.id); fatalError("Referenced client deleted") } catch {}
        do { try state.removeProject(project.id); fatalError("Referenced project deleted") } catch {}
        try Data("invalid archive".utf8).write(to: file)
        do { _ = try SiteArchive.read(from: file); fatalError("Corruption ignored") } catch {}
        print("Site archive, IDs, references, civil dates and events passed")
    }
}
