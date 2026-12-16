import Foundation
import UserNotifications

enum SiteReminders {
    static func fireDate(_ event: SiteEvent, calendar: Calendar = SiteDate.localGregorian) -> Date? {
        guard let minutes=event.reminderMinutes, SiteDate.valid(event.date), (0...43200).contains(minutes) else{return nil}
        let parts=event.date.split(separator:"-").compactMap{Int($0)}
        guard parts.count==3, (0..<1440).contains(event.minute) else{return nil}
        var components=DateComponents()
        components.year=parts[0];components.month=parts[1];components.day=parts[2]
        components.hour=event.minute/60;components.minute=event.minute%60
        guard let date=calendar.date(from:components), SiteDate.key(date,calendar:calendar)==event.date else{return nil}
        return date.addingTimeInterval(-Double(minutes)*60)
    }
    @MainActor static func authorize() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge])) ?? false
    }
    // Serialize updates so a slow previous notification request cannot restore
    // an edited or deleted event after a newer synchronization has completed.
    @MainActor private static var pending: Task<Void, Never>?
    @MainActor private static var generation = UUID()

    @MainActor static func synchronize(_ events: [SiteEvent]) async {
        let previous = pending
        let current = UUID()
        generation = current
        let task = Task { @MainActor in
            await previous?.value
            guard generation == current else { return }
            await apply(events)
        }
        pending = task
        await task.value
        if generation == current { pending = nil }
    }

    // Only manage notifications owned by Site. Leave other app requests alone.
    @MainActor private static func apply(_ events: [SiteEvent]) async {
        let center=UNUserNotificationCenter.current()
        let settings=await center.notificationSettings()
        let allowed=settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral
        let now=Date()
        let desired=events.compactMap{event -> (SiteEvent,Date)? in
            guard let date=fireDate(event),date>now else{return nil}
            return (event,date)
        }.sorted{$0.1<$1.1}.prefix(60)
        let old=await center.pendingNotificationRequests()
        let owned=old.filter{$0.identifier.hasPrefix("site-event-")}
        let keep=Set(desired.map{"site-event-"+$0.0.id.uuidString})
        center.removePendingNotificationRequests(withIdentifiers:owned.filter{!allowed || !keep.contains($0.identifier)}.map(\.identifier))
        guard allowed else{return}
        for (event,date) in desired {
            let content=UNMutableNotificationContent()
            content.title=event.title;content.body=event.notes;content.sound = .default
            let components=SiteDate.localGregorian.dateComponents([.calendar,.timeZone,.year,.month,.day,.hour,.minute,.second],from:date)
            let trigger=UNCalendarNotificationTrigger(dateMatching:components,repeats:false)
            try? await center.add(UNNotificationRequest(identifier:"site-event-"+event.id.uuidString,content:content,trigger:trigger))
        }
    }
}
