import SwiftUI
import PhotosUI
import UIKit
import Vision
struct SiteProcurementView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selectedProject: UUID?
    @State private var supplier: SiteSupplier?
    @State private var purchase: SitePurchase?
    @State private var move: SiteStockMove?
    @State private var rule: SiteStockRule?
    private var book: SiteProcurement { store.archive.procurement ?? SiteProcurement() }
    private var project: UUID? { selectedProject ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Picker(t(6), selection: Binding(get: { project }, set: { selectedProject = $0 })) {
                Text("—").tag(UUID?.none)
                ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
            }
            Section(t(192)) {
                ForEach(book.suppliers) { item in Button(item.name) { supplier = item } }
                Button(t(195)) { supplier = SiteSupplier() }.disabled(!store.available)
            }
            if let project {
                Section(t(191)) {
                    ForEach(book.purchases.filter { $0.projectID == project }) { item in
                        Button { purchase = item } label: {
                            VStack(alignment: .leading) {
                                Text(item.description)
                                Text(t(item.status.label) + " · " + t(202) + ": " + NSDecimalNumber(decimal: item.remaining).stringValue + " " + item.unit).font(.caption)
                            }
                        }
                    }
                    Button(t(193)) {
                        if let first = book.suppliers.first { purchase = SitePurchase(projectID: project, supplierID: first.id, currency: store.archive.profile.currency) }
                    }.disabled(book.suppliers.isEmpty || !store.available)
                    Text(t(206)).font(.caption)
                }
                Section(t(382)) {
                    ForEach(book.balances(project: project)) { item in
                        Button {
                            rule = book.rule(for: item.key) ?? SiteStockRule(projectID: project, material: item.key.material, unit: item.key.unit)
                        } label: {
                            VStack(alignment: .leading) {
                                LabeledContent(item.key.material, value: NSDecimalNumber(decimal: item.quantity).stringValue + " " + item.key.unit)
                                if book.low(item) {
                                    Label(SiteStockWords.low(language), systemImage: "exclamationmark.triangle")
                                        .foregroundStyle(.orange).font(.caption)
                                }
                                if let settings = book.rule(for: item.key), !settings.minimum.isEmpty {
                                    Text(SiteStockWords.minimum(language) + ": " + settings.minimum + " " + item.key.unit).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Button(t(385)) { move = SiteStockMove(projectID: project) }.disabled(!store.available)
                    Button(SiteStockWords.settings(language)) { rule = SiteStockRule(projectID: project) }.disabled(!store.available)
                    ForEach(book.moves.filter { $0.projectID == project }.sorted { $0.date > $1.date }) { item in
                        VStack(alignment: .leading) {
                            Text(item.material)
                            Text(item.date + " · " + (item.receipt ? "+" : "−") + item.quantity + " " + item.unit).font(.caption)
                        }
                    }
                }
            }
        }.navigationTitle(t(191))
            .sheet(item: $supplier) { SiteSupplierEditor(supplier: $0) }
            .sheet(item: $purchase) { SitePurchaseEditor(purchase: $0) }
            .sheet(item: $move) { SiteStockEditor(move: $0) }
            .sheet(item: $rule) { SiteStockRuleEditor(rule: $0) }
    }
}
struct SiteSupplierEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var supplier: SiteSupplier
    @State private var deleting = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(8), text: $supplier.name)
                TextField(t(9), text: $supplier.contact)
                if store.archive.procurement?.suppliers.contains(where: { $0.id == supplier.id }) == true {
                    Button(t(35), role: .destructive) { deleting = true }
                }
            }.navigationTitle(t(195))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ $0.editProcurement { SiteArchive.upsert(supplier, in: &$0.suppliers) } }) { dismiss() } } }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) { if store.update({ try $0.editProcurement { try $0.removeSupplier(supplier.id) } }) { dismiss() } }
                }
        }
    }
}
struct SitePurchaseEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var purchase: SitePurchase
    @State private var delivery: SiteDelivery?
    @State private var deleting = false
    private var old: SitePurchase? { store.archive.procurement?.purchases.first { $0.id == purchase.id } }
    private var locked: Bool { old?.status == .ordered || old?.status == .canceled }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Picker(t(192), selection: $purchase.supplierID) { ForEach(store.archive.procurement?.suppliers ?? []) { Text($0.name).tag($0.id) } }
                    TextField(t(8), text: $purchase.description)
                    TextField(t(95), text: $purchase.quantity).keyboardType(.decimalPad)
                    TextField(t(96), text: $purchase.unit)
                    TextField(t(97), text: $purchase.unitCost).keyboardType(.decimalPad)
                    TextField(t(99), text: $purchase.vat).keyboardType(.decimalPad)
                    TextField(t(13), text: $purchase.date)
                    TextField(t(204), text: $purchase.reference)
                }.disabled(locked)
                Text(purchase.currency)
                Picker(t(66), selection: $purchase.status) {
                    ForEach(old == nil ? [SitePurchaseStatus.planned] : old?.status == .ordered ? (purchase.deliveries.isEmpty ? [.ordered, .canceled] : [.ordered]) : old?.status == .canceled ? [.canceled] : SitePurchaseStatus.allCases, id: \.self) { Text(t($0.label)).tag($0) }
                }
                TextField(t(203), text: $purchase.expectedDate)
                TextField(t(21), text: $purchase.notes, axis: .vertical)
                if let a = purchase.amounts { LabeledContent(t(102), value: SiteMoney.display(a.gross, purchase.currency)) }
                Section(t(28)) {
                    ForEach(purchase.deliveries) { item in Text(item.date + " · +" + item.accepted + " / −" + item.rejected) }
                    if old?.status == .ordered && purchase.status == .ordered && purchase.remaining > 0 {
                        Button(t(194)) { delivery = SiteDelivery() }
                    }
                    LabeledContent(t(202), value: NSDecimalNumber(decimal: purchase.remaining).stringValue)
                }
                if old?.status == .planned { Button(t(35), role: .destructive) { deleting = true } }
            }.navigationTitle(t(193))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t(14)) { if store.update({ try $0.editProcurement { try $0.savePurchase(purchase) } }) { dismiss() } }.disabled(!purchase.valid || old?.status == .canceled)
                    }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) { if store.update({ try $0.editProcurement { try $0.removePurchase(purchase.id) } }) { dismiss() } }
                }
                .sheet(item: $delivery) { item in
                    SiteDeliveryEditor(delivery: item) { value in
                        var next = purchase
                        next.deliveries.append(value)
                        guard next.valid else { return false }
                        purchase = next
                        return true
                    }
                }
        }
    }
}
struct SiteDeliveryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var delivery: SiteDelivery
    @State private var invalid = false
    let append: (SiteDelivery) -> Bool
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(13), text: $delivery.date)
                TextField(t(198), text: $delivery.accepted).keyboardType(.decimalPad)
                TextField(t(199), text: $delivery.rejected).keyboardType(.decimalPad)
                TextField(t(204), text: $delivery.reference)
                TextField(t(205), text: $delivery.receivedBy)
                TextField(t(21), text: $delivery.notes)
                if invalid { Text(t(18)).foregroundStyle(.red) }
            }.navigationTitle(t(194))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if append(delivery) { dismiss() } else { invalid = true } } }
                }
        }
    }
}
struct SiteStockEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var move: SiteStockMove
    @State private var barcode = ""
    @State private var matchedBarcode: String?
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                SiteBarcodeField(code: $barcode, language: language)
                .onChange(of: barcode) { code in
                    matchedBarcode = nil
                    if let rule = store.archive.procurement?.rule(project: move.projectID, barcode: code) {
                        move.material = rule.material; move.unit = rule.unit; matchedBarcode = code
                    }
                }
                TextField(t(8), text: $move.material)
                .disabled(matchedBarcode != nil)
                TextField(t(96), text: $move.unit).disabled(matchedBarcode != nil)
                TextField(t(95), text: $move.quantity).keyboardType(.decimalPad)
                TextField(t(13), text: $move.date)
                Picker(t(66), selection: $move.receipt) { Text(t(383)).tag(true); Text(t(384)).tag(false) }
                TextField(t(21), text: $move.notes)
            }.navigationTitle(t(385))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t(14)) {
                            if store.update({ try $0.editProcurement { book in
                                if !barcode.isEmpty {
                                    let key = SiteStockKey(projectID: move.projectID, material: move.material, unit: move.unit)
                                    var rule = book.rule(for: key) ?? SiteStockRule(projectID: move.projectID, material: move.material, unit: move.unit)
                                    guard rule.barcode.isEmpty || rule.barcode == barcode else { throw SiteDataError.invalid }
                                    rule.barcode = barcode
                                    try book.saveRule(rule)
                                }
                                book.moves.append(move)
                            } }) { dismiss() }
                        }.disabled(!move.valid || !SiteStockRule.validBarcode(barcode) || !store.available)
                    }
                }
        }
    }
}

struct SiteStockRuleEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var rule: SiteStockRule
    @State private var removing = false
    private var existing: Bool { (store.archive.procurement?.stockRules ?? []).contains { $0.id == rule.id } }
    var body: some View {
        NavigationStack {
            Form {
                TextField(SiteLabels.text(8, language), text: $rule.material).disabled(existing)
                TextField(SiteLabels.text(96, language), text: $rule.unit).disabled(existing)
                TextField(SiteStockWords.minimum(language), text: $rule.minimum).keyboardType(.decimalPad)
                SiteBarcodeField(code: $rule.barcode, language: language)
                if existing {
                    Button(SiteLabels.text(35, language), role: .destructive) { removing = true }.disabled(!store.available)
                }
            }
            .navigationTitle(SiteStockWords.settings(language))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(SiteLabels.text(14, language)) {
                        if store.update({ try $0.editProcurement { try $0.saveRule(rule) } }) { dismiss() }
                    }.disabled(!rule.valid || !store.available)
                }
            }
            .confirmationDialog(SiteLabels.text(36, language), isPresented: $removing) {
                Button(SiteLabels.text(35, language), role: .destructive) {
                    var empty = rule; empty.minimum = ""; empty.barcode = ""
                    if store.update({ try $0.editProcurement { try $0.saveRule(empty) } }) { dismiss() }
                }
            }
        }
    }
}

struct SiteBarcodeField: View {
    @Binding var code: String
    let language: String
    @State private var image: PhotosPickerItem?
    @State private var camera = false
    @State private var busy = false
    @State private var invalid = false
    var body: some View {
        TextField(SiteStockWords.barcode(language), text: $code)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
        HStack {
            PhotosPicker(selection: $image, matching: .images) {
                Label(SiteLabels.text(286, language), systemImage: "barcode.viewfinder")
            }.disabled(busy)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { camera = true } label: { Label(SiteLabels.text(285, language), systemImage: "camera") }.disabled(busy)
            }
        }.buttonStyle(.borderless)
        if busy { ProgressView() }
        if invalid { Text(SiteLabels.text(18, language)).font(.caption).foregroundStyle(.secondary) }
        // Decode only the selected image on device; no external lookup.
        Color.clear.frame(height: 0)
            .task(id: image) {
                guard let image else { return }
                busy = true; invalid = false
                defer { busy = false; self.image = nil }
                do {
                    guard let data = try await image.loadTransferable(type: Data.self), data.count <= 50_000_000 else { throw SiteDataError.invalid }
                    let value = try await Self.decode(data)
                    guard !Task.isCancelled else { return }
                    code = value
                } catch { if !Task.isCancelled { invalid = true } }
            }
            .sheet(isPresented: $camera) {
                SiteCamera { photo in
                    camera = false
                    guard let data = photo?.jpegData(compressionQuality: 0.9) else { return }
                    busy = true; invalid = false
                    Task {
                        defer { busy = false }
                        do { code = try await Self.decode(data) }
                        catch { invalid = true }
                    }
                }.ignoresSafeArea()
            }
    }
    private static func decode(_ data: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNDetectBarcodesRequest()
            try VNImageRequestHandler(data: data, options: [:]).perform([request])
            let values = Set((request.results ?? []).compactMap(\.payloadStringValue)
                .filter { !$0.isEmpty && SiteStockRule.validBarcode($0) })
            guard values.count == 1, let value = values.first else { throw SiteDataError.invalid }
            return value
        }.value
    }
}

enum SiteStockWords {
    private static func pick(_ l: String, _ values: [String]) -> String {
        values[min(values.count-1, SiteLabels.languages.firstIndex(of: l) ?? 0)]
    }
    static func barcode(_ l: String) -> String {
        if l == "nl" { return "Barcode" }
        return pick(l, ["Barcode","Viivakoodi","Streckkod","Strekkode","Stregkode","Vöötkood","Svītrkods","Brūkšninis kodas","Штрихкод","Code-barres","Código de barras","Codice a barre","Barcode","Kod kreskowy","Código de barras","Čárový kód","Cod de bare","Vonalkód","Γραμμωτός κώδικας","Čiarový kód","Баркод","Barkod","Črtna koda","Штрихкод","Strikamerki"])
    }
    static func minimum(_ l: String) -> String {
        if l == "nl" { return "Minimumvoorraad" }
        return pick(l, ["Minimum stock","Vähimmäisvarasto","Minimilager","Minimumsbeholdning","Minimumslager","Miinimumvaru","Minimālais krājums","Minimalus likutis","Минимальный остаток","Stock minimum","Stock mínimo","Scorta minima","Mindestbestand","Zapas minimalny","Stock mínimo","Minimální zásoba","Stoc minim","Minimális készlet","Ελάχιστο απόθεμα","Minimálna zásoba","Минимална наличност","Minimalna zaliha","Najmanjša zaloga","Мінімальний залишок","Lágmarksbirgðir"])
    }
    static func low(_ l: String) -> String {
        if l == "nl" { return "Lage voorraad" }
        return pick(l, ["Low stock","Varasto vähissä","Lågt lager","Lav beholdning","Lav lagerbeholdning","Väike laovaru","Mazs krājums","Mažas likutis","Низкий остаток","Stock faible","Stock bajo","Scorta bassa","Niedriger Bestand","Niski stan magazynu","Stock baixo","Nízká zásoba","Stoc redus","Alacsony készlet","Χαμηλό απόθεμα","Nízka zásoba","Ниска наличност","Niska zaliha","Nizka zaloga","Низький залишок","Litlar birgðir"])
    }
    static func settings(_ l: String) -> String {
        if l == "nl" { return "Voorraadinstellingen" }
        return pick(l, ["Stock settings","Varastoasetukset","Lagerinställningar","Lagerinnstillinger","Lagerindstillinger","Lao seaded","Krājumu iestatījumi","Atsargų nustatymai","Настройки запасов","Paramètres du stock","Ajustes de stock","Impostazioni scorte","Lagereinstellungen","Ustawienia magazynu","Definições de stock","Nastavení skladu","Setări stoc","Készletbeállítások","Ρυθμίσεις αποθέματος","Nastavenia skladu","Настройки на склада","Postavke zaliha","Nastavitve zalog","Налаштування запасів","Birgðastillingar"])
    }
}
