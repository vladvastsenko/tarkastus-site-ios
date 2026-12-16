import SwiftUI
import UIKit

enum SitePhotoMarkup {
    static let colors: [UIColor] = [
        UIColor(red: 1, green: 48/255, blue: 48/255, alpha: 1),
        UIColor(red: 1, green: 218/255, blue: 0, alpha: 1),
        UIColor(red: 25/255, green: 187/255, blue: 98/255, alpha: 1),
        UIColor(red: 37/255, green: 135/255, blue: 1, alpha: 1), .white, .black
    ]
    static func original(_ photo: SitePhoto) throws -> UIImage {
        guard let image = UIImage(data: try SitePhotoStore.read(photo)),
              image.size.width > 0, image.size.height > 0,
              max(image.size.width,image.size.height) <= 2000 else { throw SiteDataError.invalid }
        return image
    }
    static func image(_ photo: SitePhoto) throws -> UIImage {
        let source = try original(photo)
        let marks = photo.marks ?? []
        guard !marks.isEmpty else { return source }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: source.size, format: format).image { renderer in
            source.draw(in: CGRect(origin: .zero, size: source.size))
            draw(marks, in: source.size, context: renderer.cgContext)
        }
    }
    static func draw(_ marks: [SitePhotoMark], in size: CGSize, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: CGRect(origin: .zero, size: size))
        let short = min(size.width,size.height)
        for mark in marks where mark.valid {
            let points = mark.points.map { CGPoint(x: CGFloat($0.x)*size.width, y: CGFloat($0.y)*size.height) }
            guard let a = points.first, let b = points.last else { continue }
            let color = colors[mark.color], width = CGFloat(mark.width)*short
            context.setStrokeColor(color.cgColor); context.setLineWidth(width)
            context.setLineCap(.round); context.setLineJoin(.round)
            let rect = CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(b.x-a.x),height:abs(b.y-a.y))
            switch mark.tool {
            case .free:
                context.beginPath(); context.addLines(between: points); context.strokePath()
            case .line, .arrow:
                context.beginPath(); context.move(to: a); context.addLine(to: b)
                if mark.tool == .arrow {
                    let angle = atan2(b.y-a.y,b.x-a.x)
                    let length = min(hypot(b.x-a.x,b.y-a.y)*0.45,max(width*4,short*0.035))
                    for delta: CGFloat in [-0.55,0.55] {
                        context.move(to:b); context.addLine(to: CGPoint(x:b.x-length*cos(angle+delta),y:b.y-length*sin(angle+delta)))
                    }
                }
                context.strokePath()
            case .rect: context.stroke(rect)
            case .oval: context.strokeEllipse(in:rect)
            case .text:
                let font = UIFont.boldSystemFont(ofSize:max(short*0.025,width*4))
                let attributes: [NSAttributedString.Key:Any] = [
                    .font:font, .foregroundColor:color, .strokeColor: mark.color == 5 ? UIColor.white : UIColor.black,
                    .strokeWidth: -2
                ]
                let text = mark.text as NSString
                let measure = text.size(withAttributes:attributes)
                UIGraphicsPushContext(context)
                text.draw(at: CGPoint(x:max(0,min(a.x,size.width-measure.width)),y:max(0,min(a.y,size.height-measure.height))),withAttributes:attributes)
                UIGraphicsPopContext()
            }
        }
    }
}

struct SitePhotoMarkupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    let photo: SitePhoto
    let save: ([SitePhotoMark]) -> Bool
    @State private var image: UIImage?
    @State private var marks: [SitePhotoMark] = []
    @State private var past: [[SitePhotoMark]] = []
    @State private var future: [[SitePhotoMark]] = []
    @State private var mode = SiteMarkTool.free.rawValue
    @State private var color = 0
    @State private var width = 0.008
    @State private var text = ""
    @State private var zoom = 1.0
    @State private var draft: [SiteMarkPoint] = []
    @State private var selected: UUID?
    @State private var movement: SitePhotoMark?
    @State private var failure = false
    @State private var discard = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    private var current: SitePhotoMark? {
        guard let tool = SiteMarkTool(rawValue: mode), !draft.isEmpty else { return nil }
        let points = tool == .free ? draft : tool == .text ? [draft[0]] : [draft[0],draft.last!]
        let mark = SitePhotoMark(tool:tool,color:color,width:width,points:points,text:tool == .text ? text.trimmingCharacters(in:.whitespacesAndNewlines) : "")
        return mark.valid ? mark : nil
    }
    private var visibleMarks: [SitePhotoMark] {
        marks.map { mark in movement?.id == mark.id ? movement! : mark } + [current].compactMap { $0 }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:8) {
                if let image {
                    GeometryReader { geo in
                        let fit = min(geo.size.width/image.size.width,geo.size.height/image.size.height)
                        let size = CGSize(width:max(1,image.size.width*fit*zoom),height:max(1,image.size.height*fit*zoom))
                        ScrollView([.horizontal,.vertical]) {
                            ZStack {
                                Image(uiImage:image).resizable().frame(width:size.width,height:size.height)
                                Canvas { context, canvasSize in
                                    context.withCGContext { SitePhotoMarkup.draw(visibleMarks,in:canvasSize,context:$0) }
                                }.allowsHitTesting(false)
                            }
                            .frame(width:size.width,height:size.height)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance:0).onChanged { value in
                                let a = point(value.startLocation,size), b = point(value.location,size)
                                if mode == "select", let mark = marks.first(where: { $0.id == selected }) {
                                    movement = mark.moved(dx:b.x-a.x,dy:b.y-a.y)
                                } else if let tool = SiteMarkTool(rawValue:mode) {
                                    if draft.isEmpty { draft = [a] }
                                    if tool == .free { if draft.count < 512 && draft.last != b { draft.append(b) } }
                                    else if tool != .text { draft = [a,b] }
                                }
                            }.onEnded { _ in
                                if let movement {
                                    change(marks.map { $0.id == movement.id ? movement : $0 })
                                } else if let mark = current { change(marks + [mark]) }
                                draft = []; movement = nil
                            },including:mode == "pan" ? .none : .all)
                        }.scrollDisabled(mode != "pan")
                    }.background(Color.black.opacity(0.85))
                } else { ProgressView() }
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        Picker(t(289),selection:$mode) {
                            ForEach(SiteMarkTool.allCases,id:\.self) { Text(t($0.label)).tag($0.rawValue) }
                            Text(t(296)).tag("pan")
                            Text(t(303)).tag("select")
                        }
                        HStack {
                            Text(t(297))
                            ForEach(0..<6,id:\.self) { index in
                                Button { color=index } label: {
                                    Circle().fill(Color(uiColor:SitePhotoMarkup.colors[index]))
                                        .overlay(Circle().stroke(color==index ? Color.accentColor : .secondary,lineWidth:color==index ? 3 : 1))
                                        .frame(width:28,height:28)
                                }.buttonStyle(.plain)
                            }
                        }
                        HStack { Text(t(298)); Slider(value:$width,in:0.002...0.04) }
                        HStack { Text(t(299)); Slider(value:$zoom,in:1...4,step:0.25) }
                        if mode == SiteMarkTool.text.rawValue || mode == "select" { TextField(t(295),text:$text).textFieldStyle(.roundedBorder) }
                        if mode == "select" {
                            Picker(t(303),selection:$selected) {
                                Text(t(304)).tag(UUID?.none)
                                ForEach(Array(marks.enumerated()),id:\.element.id) { index,mark in
                                    Text(String(index+1) + " · " + t(mark.tool.label)).tag(Optional(mark.id))
                                }
                            }
                            HStack {
                                Button(t(305)) { updateSelected() }.disabled(selected == nil)
                                Button(t(35),role:.destructive) {
                                    change(marks.filter { $0.id != selected }); selected=nil
                                }.disabled(selected == nil)
                            }
                        }
                        HStack {
                            Button { undo() } label: { Label(t(300),systemImage:"arrow.uturn.backward") }.disabled(past.isEmpty)
                            Spacer()
                            Button { redo() } label: { Label(t(301),systemImage:"arrow.uturn.forward") }.disabled(future.isEmpty)
                        }
                        Text(t(302)).font(.caption).foregroundStyle(.secondary)
                        if failure { Text(t(19)).font(.caption).foregroundStyle(.red) }
                    }.padding()
                }.frame(maxHeight:280)
            }
            .navigationTitle(t(288))
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(t(15)) { if marks == (photo.marks ?? []) { dismiss() } else { discard=true } } }
                ToolbarItem(placement:.confirmationAction) { Button(t(14)) { if save(marks) { dismiss() } else { failure=true } }.disabled(image == nil) }
            }
            .confirmationDialog(t(307),isPresented:$discard) { Button(t(306),role:.destructive) { dismiss() } }
            .interactiveDismissDisabled(marks != (photo.marks ?? []))
            .onAppear { marks=photo.marks ?? []; do { image=try SitePhotoMarkup.original(photo) } catch { failure=true } }
            .onChange(of:selected) { id in
                if let mark=marks.first(where:{$0.id==id}) { color=mark.color; width=mark.width; text=mark.text }
            }
            .onChange(of:mode) { _ in draft=[]; movement=nil }
        }
    }
    private func point(_ p: CGPoint,_ size:CGSize) -> SiteMarkPoint {
        .init(x:min(1,max(0,Double(p.x/size.width))),y:min(1,max(0,Double(p.y/size.height))))
    }
    private func change(_ next:[SitePhotoMark]) {
        guard SitePhotoMark.validList(next) else { failure=true;return }
        guard next != marks else { return }
        past.append(marks); if past.count>40 { past.removeFirst() }
        marks=next;future=[];failure=false
    }
    private func updateSelected() {
        guard var mark=marks.first(where:{$0.id==selected}) else { return }
        mark.color=color;mark.width=width
        if mark.tool == .text { mark.text=text.trimmingCharacters(in:.whitespacesAndNewlines) }
        change(marks.map{$0.id==mark.id ? mark : $0})
    }
    private func undo() { if let previous=past.popLast() { future.append(marks);marks=previous;selected=nil } }
    private func redo() { if let next=future.popLast() { past.append(marks);marks=next;selected=nil } }
}
