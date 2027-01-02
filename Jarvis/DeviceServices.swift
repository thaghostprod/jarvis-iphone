import AVFoundation
import Contacts
import EventKit
import Foundation
import UIKit
import UserNotifications

// Banner + suono anche con Jarvis in primo piano: senza delegate iOS
// nasconde le notifiche mentre l'app è aperta.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()
    func install() { UNUserNotificationCenter.current().delegate = self }
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge, .list]
    }
}

@MainActor
final class ReminderService {
    func schedule(title: String, seconds: TimeInterval, isTimer: Bool) async -> String {
        NotificationPresenter.shared.install()
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return "Permesso notifiche negato. Attivalo in Impostazioni > Jarvis > Notifiche." }
        let content = UNMutableNotificationContent()
        content.title = isTimer ? "Timer finito" : "Promemoria Jarvis"
        content.body = title
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
        do {
            try await center.add(request)
            let when = Date().addingTimeInterval(seconds)
            let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateFormat = "HH:mm"
            return isTimer ? "Timer avviato: suona alle \(f.string(from: when))." : "Promemoria salvato per le \(f.string(from: when)): \(title)"
        } catch { return "Non sono riuscito a salvare la notifica: \(error.localizedDescription)" }
    }
}

@MainActor
final class CalendarContactsService {
    private let events = EKEventStore()
    private let contacts = CNContactStore()

    func upcomingEvents() async -> String {
        do {
            guard try await events.requestFullAccessToEvents() else { return "Permesso calendario negato. Attivalo in Impostazioni > Jarvis." }
        } catch { return "Calendario non accessibile: \(error.localizedDescription)" }
        let start = Date(); let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
        let predicate = events.predicateForEvents(withStart: start, end: end, calendars: nil)
        let found = events.events(matching: predicate).sorted { $0.startDate < $1.startDate }.prefix(8)
        guard !found.isEmpty else { return "Nessun evento nei prossimi 7 giorni." }
        let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateFormat = "EEE d MMM HH:mm"
        return found.map { "• \(f.string(from: $0.startDate)) — \($0.title ?? "Senza titolo")" }.joined(separator: "\n")
    }

    func searchContact(_ name: String) async -> String {
        let granted = await withCheckedContinuation { continuation in
            contacts.requestAccess(for: .contacts) { ok, _ in continuation.resume(returning: ok) }
        }
        guard granted else { return "Permesso contatti negato. Attivalo in Impostazioni > Jarvis." }
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
        do {
            let found = try contacts.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: name), keysToFetch: keys)
            guard !found.isEmpty else { return "Nessun contatto trovato per \(name)." }
            return found.prefix(5).map { c in
                let full = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                let phones = c.phoneNumbers.map { $0.value.stringValue }.joined(separator: ", ")
                let emails = c.emailAddresses.map { String($0.value) }.joined(separator: ", ")
                return "• \(full)\(phones.isEmpty ? "" : " — \(phones)")\(emails.isEmpty ? "" : " — \(emails)")"
            }.joined(separator: "\n")
        } catch { return "Ricerca contatti fallita: \(error.localizedDescription)" }
    }
}

@MainActor
enum DeviceTools {
    static func setTorch(on: Bool) -> String {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return "Torcia non disponibile." }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            return on ? "Torcia accesa." : "Torcia spenta."
        } catch { return "Torcia non modificata: \(error.localizedDescription)" }
    }
    static func battery() -> String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        guard level >= 0 else { return "Livello batteria non disponibile." }
        let state: String
        switch UIDevice.current.batteryState {
        case .charging: state = ", in carica"
        case .full: state = ", carica completa"
        case .unplugged: state = ", non in carica"
        default: state = ""
        }
        return "Batteria al \(Int(level * 100))%\(state)."
    }
    static func open(urlString: String, label: String) -> String {
        guard let url = URL(string: urlString) else { return "Indirizzo non valido." }
        UIApplication.shared.open(url)
        return "Apro \(label)."
    }

    // Apertura verificata: controlla l'esito vero e usa il fallback web
    // se lo schema dell'app non si apre. Mai dire "Apro" senza esito.
    static func openVerified(appURL: String, fallbackURL: String?, label: String) async -> String {
        guard let url = URL(string: appURL) else { return "Indirizzo \(label) non valido." }
        if UIApplication.shared.canOpenURL(url) {
            let opened = await UIApplication.shared.open(url)
            if opened { return "Apro \(label)." }
        }
        if let fallbackURL, let web = URL(string: fallbackURL) {
            let opened = await UIApplication.shared.open(web)
            if opened { return "L'app \(label) non si è aperta: ho aperto \(label) nel browser." }
        }
        return "Non riesco ad aprire \(label): app non installata o apertura rifiutata da iOS."
    }
}
