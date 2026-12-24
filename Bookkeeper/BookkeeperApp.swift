import SwiftUI
import BookkeeperCore

@main
struct BookkeeperApp: App {
    private let store: PortfolioStore
    private let spending: SpendingStore
    private let importer: SpendingImporter

    init() {
        if let dir = LaunchRehearsal.requestedDirectory() {
            Self.rehearseLaunch(in: dir)
        }

        let snapshotDirectory = SnapshotRenderer.requestedDirectory

        if snapshotDirectory == nil {
            DataRoot.prepareForLaunch()
            LastRun.begin()
        }
        store = PortfolioStore.live()

        if let dir = snapshotDirectory {
            SnapshotRenderer.run(outputDirectory: dir)
        }

        TorService.shared.apply()

        AppSwap.clearLeftovers(for: Bundle.main.bundleURL)

        spending = SpendingStore()
        importer = SpendingImporter(store: spending)
    }

    private static func rehearseLaunch(in dir: URL) -> Never {
        guard LaunchRehearsal.isSafe(dir) else {
            print("❌ rehearsal refused: data root is \(DataRoot.url.path), not \(dir.path)")
            exit(2)
        }
        DataRoot.prepareForLaunch()
        let store = PortfolioStore.live()
        let spending = SpendingStore()
        print("🧪 rehearsed launch in \(dir.path)")
        print("   wallets \(store.hasRealWallets ? "read" : "none") · history \(store.historyPoints().count) points"
              + " · ledger \(spending.transactions.count) rows")
        exit(0)
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store, spending: spending, importer: importer, screen: .spending, opening: true)
                .frame(minWidth: 1320, minHeight: 760)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .importExport) {
                Button("Import CSV…") { importer.chooseFiles() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
        }
    }
}
