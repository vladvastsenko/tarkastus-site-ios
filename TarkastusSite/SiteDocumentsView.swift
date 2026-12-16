import SwiftUI
import PDFKit
import UIKit
import UniformTypeIdentifiers
import ImageIO

enum SitePDF {
    static func open(_ item: SiteDocument) throws -> PDFDocument {
        let url = try SiteDocumentStore.verifiedURL(item)
        guard let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.pageCount == item.pageCount else { throw SiteDataError.invalid }
        return pdf
    }
    static func importFile(_ url: URL, project: UUID, kind: SiteDocumentKind) throws -> SiteDocument {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var data = try SiteDocumentStore.checkedData(url)
        if !data.starts(with: Data("%PDF-".utf8)) {
            guard kind == .plan, let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 4000
                  ] as CFDictionary) else { throw SiteDataError.invalid }
            let image = UIImage(cgImage: cg)
            let scale = min(1600 / image.size.width, 1600 / image.size.height)
            let rect = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            data = UIGraphicsPDFRenderer(bounds: rect).pdfData { ctx in ctx.beginPage(); image.draw(in: rect) }
        }
        guard let pdf = PDFDocument(data: data), !pdf.isLocked, (1...2000).contains(pdf.pageCount) else { throw SiteDataError.invalid }
        return try SiteDocumentStore.persist(data, title: url.deletingPathExtension().lastPathComponent, project: project, kind: kind, pages: pdf.pageCount)
    }
    static func annotation(_ mark: SitePlanMark, on page: PDFPage) -> PDFAnnotation {
        let box = page.bounds(for: .cropBox)
        let size = max(12, min(box.width, box.height) * 0.045)
        let x = box.minX + box.width * mark.x
        let y = box.minY + box.height * mark.y
        let bounds = CGRect(x: x-size/2, y: y-size/2, width: size, height: size)
        let a = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        a.contents = String(mark.number)
        a.color = .systemGreen
        a.font = .boldSystemFont(ofSize: size * 0.52)
        a.fontColor = .black
        a.alignment = .center
        a.shouldPrint = true
        a.userName = "Tarkastus Site"
        return a
    }
    static func marked(_ item: SiteDocument) throws -> Data {
        let pdf = try open(item)
        for mark in item.marks {
            guard let page = pdf.page(at: mark.page) else { throw SiteDataError.invalid }
            page.addAnnotation(annotation(mark, on: page))
        }
        guard let data = pdf.dataRepresentation(), data.count <= SiteDocument.maxBytes,
              let verified = PDFDocument(data: data), !verified.isLocked, verified.pageCount == item.pageCount else { throw SiteDataError.invalid }
        return data
    }
}
struct SitePDFCanvas: UIViewRepresentable {
    let document: PDFDocument
    let marks: [SitePlanMark]
    var marking: Bool
    var onMark: (Int, Double, Double) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.maxScaleFactor = 8
        view.document = document
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        let c = context.coordinator
        c.onMark = onMark; c.marking = marking
        if view.document !== document {
            c.removeAnnotations()
            c.lastMarks = nil
            view.document = document
            view.autoScales = true
        }
        guard c.lastMarks != marks else { return }
        c.removeAnnotations()
        for mark in marks {
            if let page = document.page(at: mark.page) {
                let annotation = SitePDF.annotation(mark, on: page)
                page.addAnnotation(annotation)
                c.annotations.append((page, annotation))
            }
        }
        c.lastMarks = marks
        view.setNeedsDisplay()
    }
    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.removeAnnotations()
        coordinator.onMark = nil
        view.document = nil
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var marking = false
        var onMark: ((Int, Double, Double) -> Void)?
        var annotations: [(PDFPage, PDFAnnotation)] = []
        var lastMarks: [SitePlanMark]?
        func removeAnnotations() {
            for (page, annotation) in annotations { page.removeAnnotation(annotation) }
            annotations.removeAll()
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { marking }
        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard marking, let view = gesture.view as? PDFView, let doc = view.document,
                  let page = view.page(for: gesture.location(in: view), nearest: false) else { return }
            let point = view.convert(gesture.location(in: view), to: page)
            let box = page.bounds(for: .cropBox)
            guard box.width > 0, box.height > 0, box.contains(point) else { return }
            onMark?(doc.index(for: page), (point.x-box.minX)/box.width, (point.y-box.minY)/box.height)
        }
    }
}
struct SiteDocumentsView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selectedProject: UUID?
    @State private var importKind: SiteDocumentKind = .document
    @State private var importProject: UUID?
    @State private var importing = false
    @State private var editing: SiteDocument?
    private var project: UUID? { selectedProject ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Picker(t(6), selection: Binding(get: { project }, set: { selectedProject = $0 })) {
                Text("—").tag(UUID?.none)
                ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
            }
            if let project {
                Section(t(255)) {
                    NavigationLink { SiteReportView(projectID: project) } label: { Label(t(38), systemImage: "doc.text") }
                    NavigationLink { SiteBundleView(projectID: project) } label: { Label(t(229), systemImage: "archivebox") }
                    Button { importProject = project; importKind = .plan; importing = true } label: { Label("Import plan (PDF / image)", systemImage: "map") }.disabled(!store.available)
                    Button { importProject = project; importKind = .document; importing = true } label: { Label("Import PDF", systemImage: "doc.badge.plus") }.disabled(!store.available)
                    ForEach((store.archive.documents ?? []).filter { $0.projectID == project }.sorted { $0.createdAt > $1.createdAt }) { doc in
                        Button { editing = doc } label: {
                            VStack(alignment: .leading) {
                                Text(doc.title)
                                Text(doc.kind.rawValue + " · " + String(doc.pageCount) + " p. · " + ByteCountFormatter.string(fromByteCount: Int64(doc.bytes), countStyle: .file)).font(.caption)
                            }
                        }
                    }
                }
            }
        }.navigationTitle(t(259))
            .fileImporter(isPresented: $importing, allowedContentTypes: importKind == .plan ? [.pdf, .image] : [.pdf]) { result in
                do {
                    guard let project = importProject else { throw SiteDataError.invalid }
                    let doc = try SitePDF.importFile(result.get(), project: project, kind: importKind)
                    if store.update({ $0.saveDocument(doc) }) { editing = doc }
                } catch { store.error = error.localizedDescription }
            }
            .sheet(item: $editing) { SiteDocumentEditor(item: $0) }
    }
}
struct SiteDocumentEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var item: SiteDocument
    @State private var pdf: PDFDocument?
    @State private var marking = false
    @State private var selectedMark: UUID?
    @State private var deleteMark: UUID?
    @State private var deleting = false
    @State private var shareURL: URL?
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            VStack {
                if let pdf {
                    SitePDFCanvas(document: pdf, marks: item.marks, marking: marking) { page, x, y in
                        item.addMark(page: page, x: x, y: y)
                        selectedMark = item.marks.last?.id
                        marking = false
                        shareURL = nil
                    }.frame(minHeight: 240)
                } else { Text(t(19)).frame(maxHeight: .infinity) }
                editorForm.frame(maxHeight: 320)
            }.navigationTitle(t(37))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ $0.saveDocument(item) }) { dismiss() } }.disabled(!item.valid) }
                }
                .task {
                    do { pdf = try SitePDF.open(item); shareURL = try SiteDocumentStore.verifiedURL(item) }
                    catch { store.error = error.localizedDescription }
                }
                .onChange(of: item) { _ in shareURL = nil }
                .confirmationDialog(t(35) + "?", isPresented: Binding(get: { deleteMark != nil || deleting }, set: { if !$0 { deleteMark = nil; deleting = false } })) {
                    Button(t(35), role: .destructive) {
                        if let id = deleteMark { item.marks.removeAll { $0.id == id }; selectedMark = nil; deleteMark = nil }
                        else if deleting, store.update({ $0.documents = ($0.documents ?? []).filter { $0.id != item.id } }) { dismiss() }
                        deleting = false
                    }
                }
        }
    }
    private var editorForm: some View {
        Form {
            TextField(t(8), text: $item.title)
            if item.kind == .plan { markControls }
            if item.kind == .plan && !item.marks.isEmpty {
                Button("Save marked PDF copy") { exportMarked() }.disabled(!item.valid || pdf == nil)
            }
            if let shareURL { ShareLink(item: shareURL) }
            Button(t(35), role: .destructive) { deleting = true }
        }
    }
    private var markControls: some View {
        Section {
            Toggle("Add numbered mark", isOn: $marking)
            Picker("Mark", selection: $selectedMark) {
                Text("—").tag(UUID?.none)
                ForEach(item.marks) { mark in
                    Text("#\(mark.number) · p. \(mark.page + 1)").tag(Optional(mark.id))
                }
            }
            if let id = selectedMark, let mark = item.marks.first(where: { $0.id == id }) {
                SiteMarkFields(mark: Binding(get: { item.marks.first(where: { $0.id == id }) ?? mark }, set: { updated in
                    if let i = item.marks.firstIndex(where: { $0.id == id }) { item.marks[i] = updated }
                }), projectID: item.projectID)
                Button(t(35), role: .destructive) { deleteMark = id }
            }
        }
    }
    private func exportMarked() {
        do {
            // Validate references and save the exact current mark set before exporting.
            guard store.update({ $0.saveDocument(item) }) else { return }
            let data = try SitePDF.marked(item)
            let projectName = store.archive.projects.first(where: { $0.id == item.projectID })?.name ?? ""
            let name = SiteDocumentStore.safeName(projectName + "_" + item.title + "_marked")
            let copy = try SiteDocumentStore.persist(data, title: name, project: item.projectID, kind: .report, pages: item.pageCount)
            if store.update({ $0.saveDocument(copy) }) { shareURL = try SiteDocumentStore.verifiedURL(copy) }
        } catch { store.error = error.localizedDescription }
    }
}

private struct SiteMarkFields: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @Binding var mark: SitePlanMark
    let projectID: UUID
    private var tasks: [SiteTask] { (store.archive.plan?.tasks ?? []).filter { $0.projectID == projectID } }
    private var defects: [SiteDefect] { (store.archive.safetyBook?.defects ?? []).filter { $0.projectID == projectID } }
    private var areas: [SiteArea] { (store.archive.plan?.areas ?? []).filter { $0.projectID == projectID } }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        Group {
            TextField(t(21), text: $mark.note, axis: .vertical)
            Picker(t(64), selection: Binding(get: { mark.taskID }, set: { id in
                mark.taskID = id
                if id != nil { mark.defectID = nil }
            })) {
                Text("—").tag(UUID?.none)
                ForEach(tasks) { task in Text(task.title).tag(Optional(task.id)) }
            }
            Picker(t(390), selection: Binding(get: { mark.defectID }, set: { id in
                mark.defectID = id
                if id != nil { mark.taskID = nil }
            })) {
                Text("—").tag(UUID?.none)
                ForEach(defects) { defect in Text(defect.description).tag(Optional(defect.id)) }
            }
            Picker(t(157), selection: $mark.areaID) {
                Text("—").tag(UUID?.none)
                ForEach(areas) { area in Text(store.archive.plan?.path(area.id) ?? area.name).tag(Optional(area.id)) }
            }
        }
    }
}
