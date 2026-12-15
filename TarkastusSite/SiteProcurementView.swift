import SwiftUI
struct SiteProcurementView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selectedProject: UUID?
    @State private var supplier: SiteSupplier?
    @State private var purchase: SitePurchase?
    @State private var move: SiteStockMove?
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
                        LabeledContent(item.key.material, value: NSDecimalNumber(decimal: item.quantity).stringValue + " " + item.key.unit)
                    }
                    Button(t(385)) { move = SiteStockMove(projectID: project) }.disabled(!store.available)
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
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(8), text: $move.material)
                TextField(t(96), text: $move.unit)
                TextField(t(95), text: $move.quantity).keyboardType(.decimalPad)
                TextField(t(13), text: $move.date)
                Picker(t(66), selection: $move.receipt) { Text(t(383)).tag(true); Text(t(384)).tag(false) }
                TextField(t(21), text: $move.notes)
            }.navigationTitle(t(385))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t(14)) { if store.update({ $0.editProcurement { $0.moves.append(move) } }) { dismiss() } }.disabled(!move.valid)
                    }
                }
        }
    }
}
