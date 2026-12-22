import SwiftUI
import CloudKit
import AppKit

@main
struct TwoCentsMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppConfig.processAuthor = "mac"
        _ = PersistenceController.shared
        if ScreenshotMode.isActive {
            MainActor.assumeIsolated { ScreenshotMode.seed() }
        }
        #if DEBUG
        // scripts/setup-cloudkit-schema.sh: create the Development schema, print the result, quit.
        if SchemaSetup.isActive {
            Task { @MainActor in exit(await SchemaSetup.run() ? 0 : 1) }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            MacRootView()
                .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
                .frame(minWidth: 820, minHeight: 560)
        }
        .defaultSize(width: 1040, height: 700)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !ScreenshotMode.isActive {
                RecurringBills.postDue()
                BudgetStore.refreshSnapshot()
                BudgetNotifier.scheduleMonthSummary()
            }
        }
        .commands {
            // Two Cents → About Two Cents opens the same About page as Settings → About
            // (and Settings → About on iPhone), not the standard macOS panel.
            CommandGroup(replacing: .appInfo) { AboutMenuItem() }
            CommandGroup(after: .newItem) {
                Button("New Expense") { MacRouter.shared.showAddExpense = true }
                    .keyboardShortcut("n")
                Button("Import Transactions…") { MacRouter.shared.showFileImporter = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
        }

        Window("About Two Cents", id: AboutMenuItem.windowID) {
            NavigationStack { AboutView() }
                .frame(width: 440, height: 640)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        Settings {
            MacSettingsView()
        }
    }
}

/// The About Two Cents item in the app menu.
private struct AboutMenuItem: View {
    static let windowID = "about"
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About Two Cents") { openWindow(id: Self.windowID) }
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private var screenshotWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ScreenshotMode.isActive {
            // On headless CI macOS runners SwiftUI's WindowGroup can launch with zero
            // visible windows. Open one explicitly if none appears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, NSApplication.shared.windows.filter({ $0.isVisible }).isEmpty else { return }
                let root = MacRootView()
                    .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
                    .frame(minWidth: 820, minHeight: 560)
                let window = NSWindow(contentViewController: NSHostingController(rootView: root))
                window.title = "Two Cents"
                window.setContentSize(NSSize(width: 1000, height: 680))
                window.center()
                window.makeKeyAndOrderFront(nil)
                NSApplication.shared.activate()
                self.screenshotWindow = window
            }
            return
        }
        // Lets CloudKit push changes from the iPhones while the app is open.
        NSApplication.shared.registerForRemoteNotifications()
    }

    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in ShareAcceptance.shared.accept(metadata) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls {
                if url.isFileURL {
                    ImportCoordinator.shared.open(url)
                } else if url.scheme == "twocents", url.host == "add" {
                    // A widget's "+", or a category on the Category or Quick Log widget,
                    // which picks that category in New Expense.
                    NSApplication.shared.activate()
                    MacRouter.shared.addCategoryID = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first { $0.name == "category" }?.value.flatMap(UUID.init(uuidString:))
                    MacRouter.shared.showAddExpense = true
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class MacRouter: ObservableObject {
    static let shared = MacRouter()
    @Published var showAddExpense = false
    @Published var showFileImporter = false
    /// Category to preselect when a widget opens New Expense for one category.
    var addCategoryID: UUID?
}
