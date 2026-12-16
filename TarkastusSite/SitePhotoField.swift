import SwiftUI
import PhotosUI
import UIKit
import ImageIO

struct SitePhotoField: View {
    @AppStorage("siteLanguage") private var language = "en"
    @Binding var photos: [SitePhoto]?
    var label: Int = 33
    var locked = false
    @State private var picked: PhotosPickerItem?
    @State private var camera = false
    @State private var busy = false
    @State private var notice: String?
    @State private var removing: UUID?
    @State private var editingMarks: SitePhoto?
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(label)).font(.headline)
            ForEach(photos ?? []) { item in
                VStack(alignment: .leading) {
                    if let image = try? SitePhotoMarkup.image(item) {
                        NavigationLink {
                            ScrollView { Image(uiImage: image).resizable().scaledToFit().padding() }
                                .navigationTitle(item.caption.isEmpty ? t(33) : item.caption)
                        } label: { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 140) }
                    } else { Label(t(19), systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) }
                    if !locked && label != 336 {
                        Button { editingMarks = item } label: { Label(t(288), systemImage: "pencil.tip") }
                            .buttonStyle(.borderless).disabled(busy)
                    }
                    TextField(t(21), text: Binding(get: { photos?.first(where: { $0.id == item.id })?.caption ?? "" }, set: { value in
                        var next = photos ?? []
                        if let i = next.firstIndex(where: { $0.id == item.id }) { next[i].caption = String(value.prefix(1000)); photos = next }
                    })).disabled(locked || busy)
                    if !locked { Button(t(35), role: .destructive) { removing = item.id }.buttonStyle(.borderless).disabled(busy) }
                }
            }
            if !locked {
                HStack {
                    PhotosPicker(selection: $picked, matching: .images) { Label(t(286), systemImage: "photo.on.rectangle") }
                        .disabled(busy || (photos?.count ?? 0) >= 20)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label(t(285), systemImage: "camera") }
                            .disabled(busy || (photos?.count ?? 0) >= 20)
                    }
                }.buttonStyle(.borderless)
            }
            if busy { ProgressView() }
            if let notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
        .task(id: picked) {
            guard let selection = picked, !locked else { return }
            busy = true
            defer { busy = false; picked = nil }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self), !Task.isCancelled,
                      data.count <= 50_000_000,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 2000
                      ] as CFDictionary) else { throw SiteDataError.invalid }
                try append(UIImage(cgImage: image))
            } catch { if !Task.isCancelled { notice = error.localizedDescription } }
        }
        .sheet(item: $editingMarks) { item in
            SitePhotoMarkupEditor(photo: item) { marks in
                guard !locked, SitePhotoMark.validList(marks) else { return false }
                var next = photos ?? []
                guard let i = next.firstIndex(where: { $0.id == item.id && $0.digest == item.digest }) else { return false }
                next[i].marks = marks.isEmpty ? nil : marks
                photos = next
                return true
            }
        }
        .sheet(isPresented: $camera) {
            SiteCamera { image in
                camera = false
                if let image { do { try append(image) } catch { notice = error.localizedDescription } }
            }.ignoresSafeArea()
        }
        .confirmationDialog(t(36), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(t(35), role: .destructive) {
                if let id = removing { photos = (photos ?? []).filter { $0.id != id } }
                removing = nil
            }
        }
    }
    private func append(_ image: UIImage) throws {
        guard !locked, (photos?.count ?? 0) < 20, image.size.width > 0, image.size.height > 0 else { throw SiteDataError.invalid }
        let scale = min(1, 2000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        var result: Data?
        for quality: CGFloat in [0.85, 0.65, 0.45, 0.25] {
            if let data = rendered.jpegData(compressionQuality: quality), data.count <= 2_000_000 { result = data; break }
        }
        guard let data = result else { throw SiteDataError.invalid }
        let ref = try SitePhotoStore.write(data)
        photos = (photos ?? []) + [ref]
        notice = nil
    }
}
struct SiteCamera: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void
        init(finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }
}
