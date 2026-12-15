import SwiftUI
import Charts

struct SitePlanningView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var chosen: UUID?
    @State private var editing: SiteTask?
    private var plan: SitePlan { store.archive.plan ?? SitePlan() }
    private var project: UUID? { chosen ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private var tasks: [SiteTask] { plan.tasks.filter { $0.projectID == project }.sorted { $0.startDate < $1.startDate } }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Picker(t(6), selection: Binding(get: { project }, set: { chosen = $0 })) {
                Text("—").tag(UUID?.none)
                ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
            }
            if let project {
                NavigationLink { SiteAreaView(projectID: project, parent: nil) } label: { Label("Project structure", systemImage: "square.stack.3d.up") }
                Section("Project overview") {
                    let done = tasks.filter { $0.status == .done }.count
                    LabeledContent(t(69), value: "\(done) / \(tasks.count)")
                    let progress = tasks.isEmpty ? 0 : Double(tasks.map(\.progress).reduce(0,+)) / Double(tasks.count)
                    ProgressView(value: progress, total: 100) { Text("Average task progress") } currentValueLabel: { Text("\(Int(progress))%") }
                    LabeledContent("Overdue", value: String(tasks.filter { $0.overdue(SiteDate.key(Date())) }.count))
                    if !tasks.isEmpty {
                        NavigationLink { SiteGanttView(tasks: tasks) } label: { Label("Schedule", systemImage: "chart.bar.xaxis") }
                    }
                }
                Section(t(63)) {
                    ForEach(tasks) { task in
                        Button { editing = task } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(task.title)
                                Text(task.startDate + " → " + task.endDate).font(.caption)
                                if let area = task.areaID { Text(plan.path(area)).font(.caption2) }
                                if let worker = store.archive.timeBook?.workers.first(where: { $0.id == task.workerID }) { Text(worker.name).font(.caption) }
                                ProgressView(value: Double(task.progress), total: 100)
                                if plan.conflict(task) { Text("Schedule conflict").font(.caption).foregroundStyle(.orange) }
                                if task.overdue(SiteDate.key(Date())) { Text("Overdue").font(.caption).foregroundStyle(.red) }
                            }
                        }
                    }
                    Button(t(64)) { editing = SiteTask(projectID: project) }.disabled(!store.available)
                }
            }
        }.navigationTitle(t(63))
            .sheet(item: $editing) { SiteTaskEditor(task: $0) }
    }
}
struct SiteAreaView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    let projectID: UUID
    let parent: SiteArea?
    @State private var editing: SiteArea?
    private var plan: SitePlan { store.archive.plan ?? SitePlan() }
    var body: some View {
        List {
            ForEach(plan.areas.filter { $0.projectID == projectID && $0.parentID == parent?.id }) { area in
                HStack {
                    NavigationLink { SiteAreaView(projectID: projectID, parent: area) } label: {
                        VStack(alignment: .leading) { Text(area.name); Text(area.kind.rawValue).font(.caption) }
                    }
                    Button { editing = area } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                }
            }
            if let kind = parent == nil ? SiteAreaKind.building : parent?.kind.child {
                Button { editing = SiteArea(projectID: projectID, parentID: parent?.id, kind: kind) } label: { Label("Add " + kind.rawValue, systemImage: "plus") }.disabled(!store.available)
            }
        }.navigationTitle(parent?.name ?? "Project structure")
            .sheet(item: $editing) { SiteAreaEditor(area: $0) }
    }
}
struct SiteAreaEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var area: SiteArea
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            Form {
                Text(area.kind.rawValue)
                TextField(SiteLabels.text(8, language), text: $area.name)
                if store.archive.plan?.areas.contains(where: { $0.id == area.id }) == true {
                    Button(SiteLabels.text(35, language), role: .destructive) { deleting = true }
                }
            }.navigationTitle(area.kind.rawValue)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(SiteLabels.text(14, language)) {
                            if store.update({ $0.editPlan { SiteArchive.upsert(area, in: &$0.areas) } }) { dismiss() }
                        }
                    }
                }
                .confirmationDialog(SiteLabels.text(35, language) + "?", isPresented: $deleting) {
                    Button(SiteLabels.text(35, language), role: .destructive) {
                        if store.update({ try $0.editPlan { try $0.removeArea(area.id) } }) { dismiss() }
                    }
                }
        }
    }
}
struct SiteTaskEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var task: SiteTask
    @State private var deleting = false
    private var plan: SitePlan { store.archive.plan ?? SitePlan() }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(8), text: $task.title)
                Picker("Area", selection: $task.areaID) {
                    Text("—").tag(UUID?.none)
                    ForEach(plan.areas.filter { $0.projectID == task.projectID }) { Text(plan.path($0.id)).tag(Optional($0.id)) }
                }
                Picker(t(31), selection: $task.workerID) {
                    Text("—").tag(UUID?.none)
                    ForEach(store.archive.timeBook?.workers ?? []) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField(t(73), text: $task.startDate)
                TextField(t(74), text: $task.endDate)
                Picker(t(65), selection: Binding(get: { task.status }, set: { status in
                    task.status = status
                    if status == .done { task.progress = 100 }
                    else if task.progress == 100 { task.progress = 99 }
                })) { ForEach(SiteTaskStatus.allCases, id: \.self) { Text(t($0.label)).tag($0) } }
                Stepper("Progress: \(task.progress)%", value: Binding(get: { task.progress }, set: { n in
                    task.progress = n
                    if n == 100 { task.status = .done }
                    else if task.status == .done { task.status = .inProgress }
                }), in: 0...100, step: 5)
                Section("Work planning") {
                    TextField("Resources", text: $task.resources, axis: .vertical)
                    TextField("Materials", text: $task.materials, axis: .vertical)
                    TextField("Risks", text: $task.risks, axis: .vertical)
                    TextField("Quality requirements", text: $task.quality, axis: .vertical)
                    TextField(t(21), text: $task.notes, axis: .vertical)
                }
                Section("Predecessor tasks") {
                    ForEach(plan.tasks.filter { $0.projectID == task.projectID && $0.id != task.id }) { p in
                        Toggle(p.title, isOn: Binding(get: { task.predecessorIDs.contains(p.id) }, set: { selected in
                            task.predecessorIDs.removeAll { $0 == p.id }
                            if selected { task.predecessorIDs.append(p.id) }
                        }))
                    }
                    if plan.conflict(task) { Text("Schedule conflict").foregroundStyle(.orange) }
                }
                if plan.tasks.contains(where: { $0.id == task.id }) { Button(t(35), role: .destructive) { deleting = true } }
            }.navigationTitle(t(64))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t(14)) { if store.update({ $0.editPlan { SiteArchive.upsert(task, in: &$0.tasks) } }) { dismiss() } }.disabled(!task.valid)
                    }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) {
                        if store.update({ try $0.editPlan { try $0.removeTask(task.id) } }) { dismiss() }
                    }
                }
        }
    }
}
struct SiteGanttView: View {
    let tasks: [SiteTask]
    private func day(_ key: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        return f.date(from: key)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Chart {
                    ForEach(tasks) { task in
                        if let start = day(task.startDate), let end = day(task.endDate),
                           let exclusive = Calendar.current.date(byAdding: .day, value: 1, to: end) {
                            BarMark(xStart: .value("Start", start), xEnd: .value("End", exclusive), y: .value("Task", task.title + " · " + String(task.id.uuidString.prefix(8))))
                                .foregroundStyle(task.status == .done ? Color.green : Color.gray.opacity(0.35))
                            if task.progress > 0 && task.status != .done {
                                BarMark(xStart: .value("Start", start), xEnd: .value("Progress", start.addingTimeInterval(exclusive.timeIntervalSince(start) * Double(task.progress) / 100)), y: .value("Task", task.title + " · " + String(task.id.uuidString.prefix(8))))
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }.frame(height: max(180, CGFloat(tasks.count) * 38))
                Text("Progress is manually recorded; schedule conflicts do not automatically move dates.").font(.caption)
            }.padding()
        }.navigationTitle("Schedule")
    }
}
