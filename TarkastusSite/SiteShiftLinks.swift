import SwiftUI
struct SiteShiftLinks: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language="en"
    let project: UUID?
    @Binding var areaID: UUID?
    @Binding var taskID: UUID?
    private var areas: [SiteArea] { (store.archive.plan?.areas ?? []).filter { $0.projectID == project } }
    private var tasks: [SiteTask] { (store.archive.plan?.tasks ?? []).filter { $0.projectID == project && (areaID == nil || $0.areaID == nil || $0.areaID == areaID) } }
    var body: some View {
        Group {
            Picker(SiteLabels.text(157,language),selection:Binding(get:{areaID},set:{ value in
                areaID=value
                if let id=taskID,let task=store.archive.plan?.tasks.first(where:{$0.id==id}),let value,let taskArea=task.areaID,taskArea != value { taskID=nil }
            })) {
                Text("—").tag(UUID?.none)
                ForEach(areas){area in Text(store.archive.plan?.path(area.id) ?? area.name).tag(Optional(area.id))}
            }
            Picker(SiteLabels.text(64,language),selection:Binding(get:{taskID},set:{value in
                taskID=value
                if let value,let task=store.archive.plan?.tasks.first(where:{$0.id==value}),let area=task.areaID {areaID=area}
            })) {
                Text("—").tag(UUID?.none)
                ForEach(tasks){Text($0.title).tag(Optional($0.id))}
            }
        }.onChange(of:project){_ in areaID=nil;taskID=nil}
    }
}
