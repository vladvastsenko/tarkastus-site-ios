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
        // Check each newer project-linked module separately, without a diary
        // masking a missing reference check in removeProject.
        var linked = SiteArchive()
        linked.clients = [client]
        linked.projects = [project]
        var linkedQuality = SiteQualityBook()
        linkedQuality.meetings = [SiteMeeting(projectID: project.id)]
        linked.qualityBook = linkedQuality
        do { try linked.removeProject(project.id); fatalError("Project with meeting deleted") } catch SiteDataError.referenced {}
        precondition(linked.projects.count == 1)
        linkedQuality = SiteQualityBook()
        linkedQuality.handovers = [SiteHandover(projectID: project.id)]
        linked.qualityBook = linkedQuality
        do { try linked.removeProject(project.id); fatalError("Project with handover deleted") } catch SiteDataError.referenced {}
        precondition(linked.projects.count == 1)
        linked.qualityBook = nil
        try linked.removeProject(project.id)
        precondition(linked.projects.isEmpty)

        try Data("invalid archive".utf8).write(to: file)
        do { _ = try SiteArchive.read(from: file); fatalError("Corruption ignored") } catch {}
        var book = SiteTimeBook()
        var worker = SiteWorker(); worker.name = "Worker"; worker.hourlyRate = "20,50"
        var second = SiteWorker(); second.name = "Second"
        book.workers = [worker, second]
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func clock(_ offset: Double) -> SiteClock { SiteClock(wall: start.addingTimeInterval(offset), uptime: 100 + offset) }
        try book.start([worker.id], project: project.id, clock: clock(0))
        let id = book.timers[0].id
        try book.pause(id, clock: clock(3600))
        try book.pause(id, clock: clock(5400))
        try book.start([second.id], project: project.id, clock: clock(5400))
        let decodedBook = try JSONDecoder().decode(SiteTimeBook.self, from: JSONEncoder().encode(book))
        precondition(decodedBook == book)
        let otherTimer = book.timers.first { $0.workerID == second.id }!
        try book.stop(id, clock: clock(7200))
        precondition(book.shifts.isEmpty && book.reviews.count == 1 && book.reviews[0].worked == 5400)
        precondition(book.timers == [otherTimer])
        // A separately committed manual interval cannot make the review double-count.
        // On conflict it remains a recoverable draft with the other worker still running.
        var conflictingReview = book
        let overlappingManual = conflictingReview.reviews[0]
        try conflictingReview.addManualCrewShift(overlappingManual, workerIDs: [worker.id], newWorker: nil, projects: [project.id])
        let beforeRejectedReview = conflictingReview
        do {
            try conflictingReview.confirmReview(overlappingManual, projects: [project.id])
            fatalError("Overlapping review double-counted the manual shift")
        } catch { precondition(conflictingReview == beforeRejectedReview && conflictingReview.reviews.count == 1) }
        var restoredReview = try JSONDecoder().decode(SiteTimeBook.self, from: JSONEncoder().encode(book))
        precondition(restoredReview == book)
        var edited = restoredReview.reviews[0]
        edited.end = edited.start
        do {
            try restoredReview.confirmReview(edited, projects: [project.id])
            fatalError("Invalid reviewed shift saved")
        } catch { precondition(restoredReview == book) }
        edited = restoredReview.reviews[0]
        edited.notes = "Confirmed duration"
        try restoredReview.confirmReview(edited, projects: [project.id])
        precondition(restoredReview.reviews.isEmpty && restoredReview.shifts[0].notes == "Confirmed duration")
        precondition(restoredReview.timers == [otherTimer])
        book = restoredReview
        try book.reconcile(clock(60000))
        precondition(book.timers.isEmpty && book.shifts.count == 1)
        precondition(book.reviews.count == 1 && book.reviews[0].autoStopped && book.reviews[0].worked == 43200)
        var discard = book
        try discard.discardReview(discard.reviews[0].id)
        precondition(discard.reviews.isEmpty && discard.shifts == book.shifts)
        try book.confirmReview(book.reviews[0], projects: [project.id])
        precondition(book.shifts.count == 2 && book.shifts[1].autoStopped)
        try book.validate(projects: [project.id])
        // One clock-invalid worker must not block other workers' 12-hour cap.
        // A retroactive shift can be saved for several workers at once without disturbing a running timer.
        var crewBook = SiteTimeBook()
        var lead = worker
        lead.hourlyRate = "32"
        lead.currency = "EUR"
        var colleague = second
        colleague.hourlyRate = "29.50"
        colleague.currency = "USD"
        var newcomer = SiteWorker()
        newcomer.name = "New crew member"
        newcomer.hourlyRate = "27.50"
        crewBook.workers = [lead, colleague]
        try crewBook.start([lead.id], project: project.id, clock: clock(7200))
        let runningBefore = crewBook.timers
        let draftCrew = SiteShift(workerID: lead.id, projectID: project.id, start: clock(0).wall,
                                  end: clock(3600).wall, breakSeconds: 600, notes: "Shared break")
        try crewBook.addManualCrewShift(draftCrew, workerIDs: [lead.id, colleague.id], newWorker: newcomer, projects: [project.id])
        precondition(Set(crewBook.shifts.map(\.workerID)) == [lead.id, colleague.id, newcomer.id])
        precondition(crewBook.shifts.allSatisfy { $0.worked == 3000 && $0.notes == "Shared break" })
        precondition(crewBook.shifts.first { $0.workerID == colleague.id }?.hourlyRate == "29.50")
        precondition(crewBook.shifts.first { $0.workerID == colleague.id }?.currency == "USD")
        precondition(crewBook.timers == runningBefore)
        let savedCrew = try JSONDecoder().decode(SiteTimeBook.self, from: JSONEncoder().encode(crewBook))
        precondition(savedCrew == crewBook)
        var neverSaved = SiteWorker()
        neverSaved.name = "Do not persist on overlap"
        let crewBeforeRejectedSave = crewBook
        do {
            try crewBook.addManualCrewShift(draftCrew, workerIDs: [lead.id], newWorker: neverSaved, projects: [project.id])
            fatalError("Overlapping shift was accepted")
        } catch { precondition(crewBook == crewBeforeRejectedSave) }

        var clockFixture = SiteTimeBook()
        clockFixture.workers = [worker, second]
        try clockFixture.start([worker.id, second.id], project: project.id, clock: clock(0))
        let invalidIndex = clockFixture.timers.firstIndex { $0.workerID == worker.id }!
        clockFixture.timers[invalidIndex].anchor = start.addingTimeInterval(70_000)
        clockFixture.timers[invalidIndex].uptime = 70_100
        try clockFixture.reconcile(clock(50_000))
        precondition(clockFixture.timers.count == 1 && clockFixture.timers[0].workerID == worker.id)
        precondition(clockFixture.shifts.isEmpty && clockFixture.reviews.count == 1 && clockFixture.reviews[0].workerID == second.id)
        precondition(clockFixture.reviews[0].autoStopped && clockFixture.reviews[0].worked == 43_200)
        try clockFixture.validate(projects: [project.id])

        do { try book.removeWorker(worker.id); fatalError("Referenced worker deleted") } catch {}
        var overlapping = book.shifts[0]; overlapping.id = UUID()
        book.shifts.append(overlapping)
        do { try book.validate(projects: [project.id]); fatalError("Overlap accepted") } catch {}
        var planning = SitePlan()
        var building = SiteArea(projectID: project.id); building.name = "A"
        var entrance = SiteArea(projectID: project.id, parentID: building.id, kind: .entrance); entrance.name = "1"
        planning.areas = [building, entrance]
        var first = SiteTask(projectID: project.id); first.title = "First"; first.areaID = entrance.id
        var next = SiteTask(projectID: project.id); next.title = "Next"; next.predecessorIDs = [first.id]
        planning.tasks = [first, next]
        try planning.validate(projects: [project.id], workers: [worker.id])
        precondition(planning.path(entrance.id) == "A / 1")
        precondition(planning.conflict(next))
        do { try planning.removeArea(building.id); fatalError("Parent deleted") } catch {}
        do { try planning.removeTask(first.id); fatalError("Predecessor deleted") } catch {}
        first.predecessorIDs = [next.id]; planning.tasks[0] = first
        do { try planning.validate(projects: [project.id], workers: [worker.id]); fatalError("Cycle accepted") } catch {}
        precondition(SiteTaskStatus.allCases.map(\.label) == [67, 68, 69, 70])
        var line = SiteEstimateLine(); line.description = "Material"; line.unit = "m2"; line.quantity = "2,5"; line.unitCost = "10"; line.markup = "20"; line.vat = "25,5"
        let amounts = line.amounts("EUR")!
        precondition(amounts.cost == 25 && amounts.net == 30 && amounts.vat == Decimal(string: "7.65")! && amounts.gross == Decimal(string: "37.65")!)
        precondition(SiteMoney.round(Decimal(string: "1.005")!, currency: "EUR") == Decimal(string: "1.01")!)
        precondition(SiteMoney.amount("1.001", currency: "EUR") == nil)
        var estimate = SiteEstimate(projectID: project.id); estimate.title = "Estimate"; estimate.lines = [line]
        var expense = SiteFinanceEntry(projectID: project.id); expense.description = "Materials"; expense.net = "25"; expense.vat = "6.38"
        var foreign = expense; foreign.id = UUID(); foreign.currency = "RUB"
        let financial = SiteFinance(estimates: [estimate], entries: [expense, foreign])
        try financial.validate(projects: [project.id])
        precondition(financial.balance(project: project.id, currency: "EUR").net == -25)
        var procurement = SiteProcurement()
        var supplier = SiteSupplier(); supplier.name = "Supplier"
        procurement.suppliers = [supplier]
        var purchase = SitePurchase(projectID: project.id, supplierID: supplier.id)
        purchase.description = "Tile"; purchase.quantity = "10"; purchase.unit = "m2"; purchase.unitCost = "20"; purchase.vat = "25.5"
        try procurement.savePurchase(purchase)
        purchase.status = .ordered; try procurement.savePurchase(purchase)
        var delivery = SiteDelivery(); delivery.accepted = "6"; delivery.reference = "D1"; delivery.receivedBy = "Worker"
        purchase.deliveries = [delivery]; try procurement.savePurchase(purchase)
        try procurement.validate(projects: [project.id])
        precondition(procurement.balances(project: project.id).first?.quantity == 6)
        var move = SiteStockMove(projectID: project.id); move.material = " tile "; move.unit = "M2"; move.quantity = "4"; move.receipt = false
        procurement.moves.append(move)
        try procurement.validate(projects: [project.id])
        precondition(procurement.balances(project: project.id).first?.quantity == 2)
        var stockRule = SiteStockRule(projectID: project.id, material: "TILE", unit: "m2")
        stockRule.minimum = "3"; stockRule.barcode = "0123456789012"
        try procurement.saveRule(stockRule)
        precondition(procurement.low(procurement.balances(project: project.id).first!))
        precondition(procurement.rule(project: project.id, barcode: "0123456789012")?.id == stockRule.id)
        var duplicate = SiteStockRule(projectID: project.id, material: "Other", unit: "pcs")
        duplicate.barcode = stockRule.barcode
        do { try procurement.saveRule(duplicate); fatalError("Duplicate barcode accepted") } catch {}
        let legacy = try JSONDecoder().decode(SiteProcurement.self, from: Data("{\"suppliers\":[],\"purchases\":[],\"moves\":[]}".utf8))
        precondition(legacy.stockRules == nil)
        move.id = UUID(); procurement.moves.append(move)
        do { try procurement.validate(projects: [project.id]); fatalError("Negative stock accepted") } catch {}
        var safety = SiteSafetyRound(projectID: project.id)
        safety.participants = "Inspector"; safety.scope = "Site"; safety.date = "2026-12-15"
        precondition(safety.score == nil && safety.valid)
        safety.counts = [SiteSafetyCount(zone: "A", correct: 7, incorrect: 2)]
        precondition(safety.score == Decimal(string: "77.8")!)
        var finding = SiteSafetyFinding(zone: "A", description: "Unsafe opening", action: "Secure", responsible: "Worker", dueDate: "2026-12-15", immediateDanger: true)
        safety.findings = [finding]
        precondition(safety.valid)
        finding.dueDate = "2026-12-16"; safety.findings = [finding]
        precondition(!safety.valid)
        finding.dueDate = safety.date; finding.closedDate = safety.date; safety.findings = [finding]
        precondition(!safety.valid)
        finding.closureNote = "Checked repair"; safety.findings = [finding]
        precondition(safety.valid)
        var defect = SiteDefect(projectID: project.id); defect.description = "Defect"; defect.areaID = entrance.id; defect.workerID = worker.id
        let safetyBook = SiteSafetyBook(rounds: [safety], defects: [defect])
        try safetyBook.validate(projects: [project.id], workers: [worker.id], areas: [building, entrance])
        precondition(safetyBook.deadlines(safety.date).isEmpty)
        do { try safetyBook.validate(projects: [project.id], workers: [worker.id], areas: []); fatalError("Missing area accepted") } catch {}
        var quality = SiteQualityBook()
        var handover = SiteHandover(projectID: project.id)
        handover.title = "Handover"; handover.participants = "Team"; handover.scope = "Site"; handover.date = "2026-12-15"
        handover.defects = [SiteCorrection(location: "Room", description: "Repair", action: "Correct", responsible: "Worker", dueDate: "2026-12-16")]
        try quality.saveHandover(handover)
        handover.decision = .accepted; handover.decisionDate = handover.date; handover.decidedBy = "Inspector"; handover.reference = "Minutes"
        do { try quality.saveHandover(handover); fatalError("Accepted open defects") } catch {}
        handover.decision = .reserved
        try quality.saveHandover(handover)
        handover = quality.handovers[0]
        precondition(handover.openAtDecision.count == 1)
        handover.defects[0].closedDate = "2026-12-16"; handover.defects[0].verifiedBy = "Inspector"; handover.defects[0].closureNote = "Checked"
        try quality.saveHandover(handover)
        precondition(quality.handovers[0].openAtDecision.count == 1)
        handover.title = "Changed"
        do { try quality.saveHandover(handover); fatalError("Changed locked decision") } catch {}

        do { try quality.removeHandover(handover.id); fatalError("Finalized handover removed") } catch SiteDataError.referenced {}
        var draftToRemove = SiteHandover(projectID: project.id)
        draftToRemove.title = "Draft"; draftToRemove.participants = "Team"; draftToRemove.scope = "Site"
        try quality.saveHandover(draftToRemove)
        try quality.removeHandover(draftToRemove.id)
        precondition(quality.handovers.map(\.id) == [handover.id])
        var warrantyRemovalFixture = SiteWarranty(projectID: project.id)
        warrantyRemovalFixture.title = "Warranty"; warrantyRemovalFixture.scope = "Site"
        warrantyRemovalFixture.provider = "Contractor"; warrantyRemovalFixture.reference = "Contract"
        var openEventFixture = SiteWarrantyEvent()
        openEventFixture.correction = SiteCorrection(location: "Room", description: "Repair", action: "Correct", responsible: "Worker")
        warrantyRemovalFixture.events = [openEventFixture]
        try quality.saveWarranty(warrantyRemovalFixture)
        warrantyRemovalFixture.events = []
        try quality.saveWarranty(warrantyRemovalFixture)
        precondition(quality.warranties.first(where: { $0.id == warrantyRemovalFixture.id })?.events.isEmpty == true)
        try quality.removeWarranty(warrantyRemovalFixture.id)
        openEventFixture.correction.closedDate = openEventFixture.date
        openEventFixture.correction.verifiedBy = "Inspector"
        openEventFixture.correction.closureNote = "Checked"
        warrantyRemovalFixture.events = [openEventFixture]
        try quality.saveWarranty(warrantyRemovalFixture)
        do { try quality.removeWarranty(warrantyRemovalFixture.id); fatalError("Closed warranty evidence removed") } catch SiteDataError.referenced {}
        warrantyRemovalFixture.events = []
        do { try quality.saveWarranty(warrantyRemovalFixture); fatalError("Closed warranty event removed") } catch SiteDataError.referenced {}

        var checklistTemplate = SiteChecklistTemplate(); checklistTemplate.title = "Room"; checklistTemplate.raw = "Door\nFloor"
        var run = SiteChecklist(projectID: project.id, template: checklistTemplate)
        checklistTemplate.raw = "Changed"; run.checks[0] = true
        precondition(run.valid && run.items == ["Door","Floor"] && run.checks == [true,false])
        quality.templates = [checklistTemplate]; quality.checklists = [run]
        try quality.validate(projects: [project.id])
        let photoRoot = folder.appendingPathComponent("photos")
        let photo = try SitePhotoStore.write(Data([1, 2, 3]), root: photoRoot)
        precondition(SitePhoto.validList([photo]) && !SitePhoto.validList([photo, photo]))
        let mark = SitePhotoMark(tool: .arrow, points: [.init(x: 0.2, y: 0.3), .init(x: 0.8, y: 0.9)])
        precondition(mark.valid && mark.moved(dx: 4, dy: -4).valid)
        precondition(!SitePhotoMark.validList([mark, mark]))
        var invalidMark = mark; invalidMark.points[0].x = -1
        precondition(!invalidMark.valid)
        var markedPhoto = photo; markedPhoto.marks = [mark]
        precondition(markedPhoto.digest == photo.digest && markedPhoto.fileName == photo.fileName && markedPhoto.valid)
        let roundTripMark = try JSONDecoder().decode(SitePhoto.self, from: JSONEncoder().encode(markedPhoto))
        precondition(roundTripMark == markedPhoto)
        var pngRef = photo; pngRef.encoding = "png"
        precondition(pngRef.valid && pngRef.fileName.hasSuffix(".png") && photo.fileName.hasSuffix(".jpg"))
        precondition((try? SiteBackup.checkedPath("photos/" + pngRef.fileName, root: FileManager.default.temporaryDirectory)) != nil)
        let decodedPNGRef = try JSONDecoder().decode(SitePhoto.self, from: JSONEncoder().encode(pngRef))
        precondition(decodedPNGRef == pngRef)
        let photoBytes = try SitePhotoStore.read(photo, root: photoRoot)
        precondition(photoBytes == Data([1, 2, 3]))
        try Data([3, 2, 1]).write(to: photoRoot.appendingPathComponent(photo.fileName))
        do { _ = try SitePhotoStore.read(photo, root: photoRoot); fatalError("Changed photo accepted") } catch {}
        let docRoot = folder.appendingPathComponent("pdf")
        let bytes = Data("%PDF-1.7 test".utf8)
        var planDoc = try SiteDocumentStore.persist(bytes, title: "Plan", project: project.id, kind: .plan, pages: 2, root: docRoot)
        planDoc.addMark(page: 1, x: 0.2, y: 0.5)
        planDoc.addMark(page: 0, x: 0.7, y: 0.9)
        planDoc.marks.removeFirst()
        planDoc.addMark(page: 0, x: 0.3, y: 0.5)
        precondition(planDoc.valid && planDoc.marks.map(\.number) == [2,3])
        let docURL = try SiteDocumentStore.verifiedURL(planDoc, root: docRoot)
        let shared = try SiteDocumentStore.shareURL(planDoc,root:docRoot,temporary:docRoot)
        precondition(shared.lastPathComponent == SiteDocumentStore.safeName(planDoc.title)+".pdf")
        precondition(shared != docURL && (try! Data(contentsOf:shared)) == bytes)
        try FileManager.default.removeItem(at:shared.deletingLastPathComponent())
        precondition(SiteDocumentStore.reportName(site:"Kohde A",detail:"Asunto 12",title:"Raportti",date:"2026-12-16") == "Kohde A_Asunto 12_Raportti_2026-12-16")
        precondition(SiteDocumentStore.safeName(String(repeating:"界",count:200)).utf8.count <= 180)
        precondition(SitePDFWords.rows.count == 26 && SitePDFWords.rows.values.allSatisfy{$0.count==7})
        precondition(SiteReportKind.meetings.title(language:"et",label:{String($0)}) == "Koosolekuprotokollid")
        precondition(try! Data(contentsOf: docURL) == bytes)
        try Data("%PDF-1.7 fake".utf8).write(to: docURL)
        do { _ = try SiteDocumentStore.verifiedURL(planDoc, root: docRoot); fatalError("Changed PDF accepted") } catch {}
        var reportArchive = state
        reportArchive.diary = [SiteDiary(projectID: project.id, date: "2026-12-15", workPerformed: "Installed door")]
        let report = try SiteReportBuilder.build(.diary, archive: reportArchive, projectID: project.id, language: "en", currency: "EUR", from: "2026-12-15", to: "2026-12-15") { String($0) }
        precondition(report.lines.contains(where: { $0.contains("Installed door") }))
        precondition(!report.lines.contains(where:{$0.hasPrefix("25:") || $0.hasPrefix("21:") || $0.hasPrefix("26:")}))
        reportArchive.diary[0].workerCount=0
        let zeroReport=try SiteReportBuilder.build(.diary,archive:reportArchive,projectID:project.id,language:"en",currency:"EUR"){String($0)}
        precondition(zeroReport.lines.contains("26: 0"))
        var meetingArchive=reportArchive
        var qualityForMeeting=SiteQualityBook()
        var emptyMeeting=SiteMeeting(projectID:project.id);emptyMeeting.title="Coordination";emptyMeeting.participants="Inspector";emptyMeeting.agenda="   ";emptyMeeting.decisions=""
        qualityForMeeting.meetings=[emptyMeeting];meetingArchive.qualityBook=qualityForMeeting
        let meetingReport=try SiteReportBuilder.build(.meetings,archive:meetingArchive,projectID:project.id,language:"en",currency:"EUR"){String($0)}
        precondition(!meetingReport.lines.contains(where:{$0.hasPrefix("Agenda:") || $0.hasPrefix("Decisions:")}))
        do { _ = try SiteReportBuilder.build(.diary, archive: reportArchive, projectID: project.id, language: "en", currency: "EUR", from: "2026-12-16") { String($0) }; fatalError("Empty report accepted") } catch {}
        var pdfLayout = SitePDFLayout()
        pdfLayout.placements[.company] = SitePDFPlacement(enabled: true, right: true, bottom: false, pages: .first)
        precondition(pdfLayout.valid && pdfLayout.placement(.company).pages.visible(1,3))
        precondition(!pdfLayout.placement(.company).pages.visible(2,3))
        precondition(pdfLayout.placement(.signature).pages == .last && !pdfLayout.placement(.signature).enabled)
        let roundTripLayout = try JSONDecoder().decode(SitePDFLayout.self, from: JSONEncoder().encode(pdfLayout))
        precondition(roundTripLayout == pdfLayout)
        for count in SitePDFLayout.photoCounts {
            pdfLayout.photoCount = count
            let grid = SitePDFLayout.grid(count)
            precondition(pdfLayout.valid && grid.columns * grid.rows == count)
        }
        pdfLayout.photoCount = 8; precondition(!pdfLayout.valid)
        let objectFolder = try SiteDrivePolicy.objectFolder(client:"Customer",project:"House")
        precondition(objectFolder=="Customer — House")
        precondition(SiteDrivePolicy.rootName=="Tarkastus_PDF")
        precondition(SiteDrivePolicy.isPDF(SiteDrivePolicy.fileName("Report",id:UUID())))
        precondition(!SiteDrivePolicy.isPDF("draft-test.pdf") && !SiteDrivePolicy.isPDF("tarkastus-pending-test.pdf"))
        // Cross-platform staging and draft names must never enter the finished PDF archive.
        for name in ["TARKASTUS-PENDING-x.PDF", "tarkastus-pdf-upload-x.pdf", "TARKASTUS-PDF-UPLOAD-x.PDF", "DRAFT-TarkastusPro-x.pdf", "draft-test.pdf", " report.pdf", "report.pdf ", "bad\nname.pdf", ".pdf", "nested/report.pdf"] {
            precondition(!SiteDrivePolicy.isPDF(name), "Unsafe shared PDF name: " + name)
        }
        for name in ["Report.PDF", "Отчёт.pdf", "Kohde 1.pdf", "Äänekoski.pdf"] {
            precondition(SiteDrivePolicy.isPDF(name), "Valid shared PDF name: " + name)
        }
        precondition(!SiteDrivePolicy.folder("_sync") && !SiteDrivePolicy.folder("Private_Backups"))
        let backupRoot=folder.appendingPathComponent("backup-source")
        var snapshot=state
        let evidence=try SitePhotoStore.write(Data([7,8,9]),root:backupRoot.appendingPathComponent("photos"))
        var annotatedEvidence = evidence; annotatedEvidence.marks = [mark]
        snapshot.diary[0].photos=[annotatedEvidence]
        let document=try SiteDocumentStore.persist(Data("%PDF-1.7 data".utf8),title:"Test",project:project.id,kind:.plan,pages:1,root:backupRoot.appendingPathComponent("pdf"))
        snapshot.documents=[document]
        let backupBytes=try SiteBackup.create(archive:snapshot,language:"ru",root:backupRoot)
        let (decodedBackup,backupState)=try SiteBackup.read(backupBytes)
        precondition(backupState==snapshot && decodedBackup.attachments.count==2)
        let rollbackRoot=folder.appendingPathComponent("rollback")
        let existingItem=decodedBackup.attachments[0]
        let existingURL=try SiteBackup.checkedPath(existingItem.path,root:rollbackRoot)
        try FileManager.default.createDirectory(at:existingURL.deletingLastPathComponent(),withIntermediateDirectories:true)
        try existingItem.data.write(to:existingURL)
        do {
            try SiteBackup.install(decodedBackup.attachments,root:rollbackRoot) { throw SiteDataError.invalid }
            fatalError("Failed restore commit accepted")
        } catch {}
        let preservedItem=try Data(contentsOf:existingURL)
        precondition(preservedItem==existingItem.data)
        for item in decodedBackup.attachments.dropFirst() {
            let removed=try SiteBackup.checkedPath(item.path,root:rollbackRoot)
            precondition(!FileManager.default.fileExists(atPath:removed.path))
        }
        let target=folder.appendingPathComponent("restore/state.json")
        let (restoredBackup,restoredLanguage)=try SiteBackup.restore(backupBytes,current:SiteArchive(),file:target)
        precondition(restoredBackup==snapshot && restoredLanguage=="ru")
        let diskState=try SiteArchive.read(from:target)
        precondition(diskState==snapshot)
        do { _ = try SiteBackup.restore(backupBytes,current:snapshot,file:target);fatalError("Nonempty archive overwritten") }catch{}
        let broken=SiteBackup(state:decodedBackup.state,checksum:decodedBackup.checksum,language:"ru",attachments:[])
        do { _ = try SiteBackup.read(JSONEncoder().encode(broken));fatalError("Missing files accepted") }catch{}
        var linkedBook=SiteTimeBook()
        linkedBook.workers=[worker]
        try linkedBook.start([worker.id],project:project.id,clock:clock(0),areaID:building.id)
        try linkedBook.validateLinks(plan:planning)
        precondition(linkedBook.workersOnSite(day:SiteDate.key(start),clock:clock(100))==1)
        try linkedBook.stop(linkedBook.timers[0].id,clock:clock(3600))
        precondition(linkedBook.shifts.isEmpty && linkedBook.reviews[0].areaID==building.id)
        do {try linkedBook.validateLinks(plan:SitePlan());fatalError("Missing linked area accepted")}catch{}
        let receipt = SiteReceiptParser.parse("16.12.2026\nYhteensä 125,50 EUR\nALV 25,50 EUR")
        precondition(receipt.date == "2026-12-16" && receipt.gross == "125.5" && receipt.vat == "25.5" && receipt.net == "100" && receipt.currency == "EUR")
        let ambiguousReceipt = SiteReceiptParser.parse("Total 10.00\nTotal 20.00\nVAT 2.00")
        precondition(ambiguousReceipt.gross == nil && ambiguousReceipt.net == nil)
        precondition(SiteReceiptParser.parse("Total 100\nVAT 25").net == nil)
        precondition(SiteReceiptParser.parse("Total 20.00 EUR\nVAT 30.00").net == nil)
        precondition(SiteReceiptParser.parse("2026-12-16\n17.12.2026\nEUR GBP").date == nil)
        precondition(SiteReceiptParser.parse("2026-12-16\n17.12.2026\nEUR GBP").currency == nil)
        var bundleState=state
        var bundleQuality=SiteQualityBook()
        var draftHandover=SiteHandover(projectID:project.id); draftHandover.title="Draft"
        var acceptedHandover=SiteHandover(projectID:project.id); acceptedHandover.title="Accepted"; acceptedHandover.decision = .accepted
        let otherProject=UUID()
        var foreignHandover=SiteHandover(projectID:otherProject); foreignHandover.decision = .accepted
        bundleQuality.handovers=[draftHandover,acceptedHandover,foreignHandover]
        bundleState.qualityBook=bundleQuality
        let customerChoices=SiteBundlePolicy.choices(bundleState,project:project.id,internalArchive:false)
        precondition(customerChoices.count==1 && customerChoices[0].recordID==acceptedHandover.id)
        let internalChoices=SiteBundlePolicy.choices(bundleState,project:project.id,internalArchive:true)
        precondition(internalChoices.contains{$0.kind == .diary})
        precondition(internalChoices.contains{$0.recordID == draftHandover.id})
        precondition(!internalChoices.contains{$0.recordID == foreignHandover.id})
        var metricState=bundleState
        var metricFinance=SiteFinance()
        var euro=SiteFinanceEntry(projectID:project.id,currency:"EUR"); euro.description="Tile"; euro.net="100"; euro.vat="25"
        var gbp=SiteFinanceEntry(projectID:project.id,currency:"GBP"); gbp.description="Tools"; gbp.net="50"; gbp.vat="10"
        var otherProjectEntry=SiteFinanceEntry(projectID:otherProject,currency:"EUR"); otherProjectEntry.description="Other"; otherProjectEntry.net="900"; otherProjectEntry.vat="0"
        metricFinance.entries=[euro,gbp,otherProjectEntry]; metricState.finance=metricFinance
        let metrics=SiteProjectMetrics.calculate(metricState,project:project.id)
        precondition(metrics.finances.count==2 && metrics.finances.first{$0.currency=="EUR"}?.expense==100)
        precondition(metrics.finances.first{$0.currency=="GBP"}?.expense==50)
        precondition((1...7).contains(metrics.week.count) && metrics.week.last?.date==SiteDate.key(Date()))
        print("Site models, backup, receipt, bundle, metrics and linked shift tests passed")
    }
}
