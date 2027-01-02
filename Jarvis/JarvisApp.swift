import SwiftUI

@main
struct JarvisApp: App {
    init() { NotificationPresenter.shared.install() }
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
