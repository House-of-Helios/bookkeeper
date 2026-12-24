import SwiftUI
import AppKit
import BookkeeperCore

@MainActor
enum SnapshotRenderer {

    private(set) static var isRendering = false


    private static let sizes: [(name: String, size: CGSize)] = [
        ("settings",  CGSize(width: 1320, height: 900)),
        ("addtoken",     CGSize(width: 420, height: 120)),
        ("addtoken-all",  CGSize(width: 420, height: 300)),
        ("dock",      CGSize(width: 1200, height: 800)),
        ("landing",        CGSize(width: 1440, height: 900)),
        ("landing-update", CGSize(width: 1440, height: 900)),
        ("spending",       CGSize(width: 1440, height: 1150)),
        ("spending-drill", CGSize(width: 1440, height: 1150)),
        ("spending-light", CGSize(width: 1440, height: 1150)),
        ("spending-edit",  CGSize(width: 1440, height: 1150)),
        ("transactions",       CGSize(width: 1440, height: 1150)),
        ("transactions-edit",  CGSize(width: 1440, height: 1150)),
        ("teach",              CGSize(width: 1440, height: 1150)),
        ("transactions-light", CGSize(width: 1440, height: 1150)),
        ("window-crypto",   CGSize(width: 1440, height: 1000)),
        ("window-spending", CGSize(width: 1440, height: 1150)),
        ("update-pill",     CGSize(width: 1440, height: 400)),
        ("update-sheet",    CGSize(width: 480, height: 520)),
        ("report-light",    CGSize(width: 560, height: 800)),
        ("update-ring",     CGSize(width: 1440, height: 400)),
        ("spending-income",   CGSize(width: 1440, height: 1150)),
        ("spending-total",    CGSize(width: 1440, height: 1150)),
        ("spending-merchant", CGSize(width: 1440, height: 1150)),
        ("crypto",        CGSize(width: 1440, height: 1150)),
        ("crypto-drill",  CGSize(width: 1440, height: 1150)),
        ("crypto-wallet", CGSize(width: 1440, height: 1150)),
        ("crypto-wallets", CGSize(width: 1440, height: 1150)),
        ("crypto-networks", CGSize(width: 1440, height: 1150)),
        ("crypto-network", CGSize(width: 1440, height: 1150)),
        ("crypto-new", CGSize(width: 1440, height: 1150)),
        ("crypto-edit", CGSize(width: 1440, height: 1150)),
        ("crypto-usdc", CGSize(width: 1440, height: 1150)),
        ("crypto-color", CGSize(width: 1440, height: 1150)),
        ("crypto-newwallet", CGSize(width: 1440, height: 1150)),
        ("crypto-price", CGSize(width: 1440, height: 1150)),
        ("settings-spending", CGSize(width: 1320, height: 900)),
        ("budget",       CGSize(width: 1440, height: 1500)),
        ("budget-light", CGSize(width: 1440, height: 1500)),
        ("budget-parts", CGSize(width: 700, height: 520)),
    ]

    static func run(outputDirectory: String) {
        let dir = URL(fileURLWithPath: (outputDirectory as NSString).expandingTildeInPath)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        isRendering = true
        let store = PortfolioStore.mock()
        let (spending, importer) = SpendingMock.make()

        for (name, size) in sizes {
            let ledger = name.hasPrefix("spending") || name.hasPrefix("transactions") || name == "teach"
                || name.hasPrefix("budget")
                || name == "window-spending" || name == "settings-spending"
            let light = name.hasSuffix("-light") || ProcessInfo.processInfo.environment["BOOKKEEPER_SNAPSHOT_LIGHT"] == "1"
            spending.setTheme(light ? .light : (ledger ? .dark : .black))
            let ink = Ink.resolve(spending.settings.theme, systemIsDark: true)
            Look.shared.ink = ink
            let screen = Group {
                switch name {
                case "settings": SettingsView(store: store).content
                case "settings-spending":
                    SettingsView(store: store, mode: .spending, spending: spending, importer: importer).content
                case "window-crypto":
                    RootView(store: store, spending: spending, importer: importer, rendering: true)
                case "landing-update":
                    OpeningView(stage: .landing,
                                update: UpdateInfo(version: "0.2.0", notes: "Updates reopen the app on their own; a newer build shows here."),
                                onSettled: {}, onPick: { _ in })
                        .environment(\.ink, Ink.resolve(spending.settings.theme, systemIsDark: true))
                case "landing":
                    RootView(store: store, spending: spending, importer: importer, rendering: true, opening: true)
                case "update-pill":
                    RootView(store: store, spending: spending, importer: importer, screen: .spending, rendering: true,
                             update: Self.sampleUpdate)
                case "update-sheet":
                    UpdateSheet(update: Self.sampleUpdate, current: "0.1.1", rendering: true, onLater: {}, onInstall: {})
                        .environment(\.ink, Ink.resolve(spending.settings.theme, systemIsDark: true))
                case "report-light":
                    ReportSheet(facts: Self.sampleFacts, rendering: true, onClose: {})
                        .environment(\.ink, ink)
                case "update-ring":
                    let _ = Updater.shared.showForSnapshot(Self.sampleUpdate, progress: 0.62)
                    RootView(store: store, spending: spending, importer: importer, screen: .spending, rendering: true,
                             update: Self.sampleUpdate)
                case "window-spending":
                    RootView(store: store, spending: spending, importer: importer, screen: .spending, rendering: true)
                case "addtoken":
                    NetworkChoiceRow(names: MockData.usdcNetworks, selected: "HyperEVM") { _ in }
                        .padding(14)
                case "addtoken-all":
                    NetworkChoiceRow(names: MockData.usdcNetworks, selected: "HyperEVM",
                                     onPick: { _ in }, startExpanded: true)
                        .padding(14)
                case "dock":     RootView(store: store, spending: spending, importer: importer)
                case "spending", "spending-drill", "spending-light", "spending-edit", "spending-income",
                     "spending-total", "spending-merchant":
                    SpendingView(store: spending, importer: importer,
                                 model: spendingModel(name, spending), rendering: true)
                case "crypto-new":
                    CryptoView(store: newWalletStore(), rendering: true).environment(\.ink, ink)
                case "crypto", "crypto-drill", "crypto-wallet", "crypto-wallets", "crypto-networks", "crypto-network", "crypto-edit", "crypto-usdc", "crypto-color", "crypto-newwallet", "crypto-price":
                    CryptoView(store: store, model: cryptoModel(name, store), rendering: true).environment(\.ink, ink)
                case "transactions", "transactions-edit", "transactions-light":
                    TransactionsView(store: spending, importer: importer,
                                     model: transactionsModel(name, spending), rendering: true)
                case "budget", "budget-light":
                    BudgetView(store: spending, rendering: true)
                case "budget-parts":
                    budgetParts(spending)
                case "teach":
                    TeachBankSheet(importer: importer, request: SpendingMock.teachRequest(), rendering: true)
                        .environment(\.ink, light ? ink : .night)
                default:         EmptyView()
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(Theme.ground)
            .preferredColorScheme(ink.colorScheme)
            .environment(\.colorScheme, ink.colorScheme)

            let renderer = ImageRenderer(content: screen)
            renderer.scale = 2
            renderer.proposedSize = .init(size)

            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:])
            else {
                FileHandle.standardError.write(Data("could not render \(name)\n".utf8))
                continue
            }
            let out = dir.appendingPathComponent("\(name).png")
            try? png.write(to: out)
            print(out.path)
        }
        exit(0)
    }

    @ViewBuilder private static func budgetParts(_ store: SpendingStore) -> some View {
        if let m = store.budgetMonths.last {
            let lines = store.budget(for: m).groups.flatMap(\.lines)
            HStack(alignment: .top, spacing: 40) {
                if let g = lines.first(where: { $0.category.id == "groc" }) { PlanEditor(store: store, line: g, month: m) }
                if let e = lines.first(where: { $0.category.id == "eat" }) { BudgetTip(store: store, line: e, month: m) }
            }
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Ink.resolve(store.settings.theme, systemIsDark: true).ground)
            .environment(\.ink, Ink.resolve(store.settings.theme, systemIsDark: true))
        }
    }

    private static func spendingModel(_ name: String, _ store: SpendingStore) -> SpendingScreenModel {
        let m = SpendingScreenModel(store: store)
        switch name {
        case "spending-drill", "spending-light": m.drill = "groc"; m.focus = "groc"
        case "spending-edit": m.editing = "eat"
        case "spending-income": m.lens = .income
        case "spending-total": m.lens = .all
        case "spending-merchant":
            m.drill = "groc"; m.focus = "groc"
            if let top = m.merchants("groc").first {
                m.editingMerchant = true
                m.editingLine = m.newestLine(merchant: top.name, in: "groc")?.id
            }
        default: break
        }
        return m
    }

    private static func newWalletStore() -> PortfolioStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bk-snap-\(UUID().uuidString)")
        let secret = SecretStore(directory: dir)
        for w in MockData.wallets + [Wallet(id: "Testing 3", nickname: "Testing 3")] {
            secret.addWallet(WalletSecret(nickname: w.nickname))
        }
        return PortfolioStore(wallets: MockData.wallets + [Wallet(id: "Testing 3", nickname: "Testing 3")],
                              holdings: MockData.holdings, prices: MockData.prices,
                              secret: secret, history: HistoryStore(directory: dir))
    }

    private static func cryptoModel(_ name: String, _ store: PortfolioStore) -> CryptoModel {
        let m = CryptoModel(store: store)
        if name == "crypto-drill" { m.drill = m.slices.first?.id }
        if name == "crypto-wallet" { m.lens = .wallet; m.drill = m.slices.first?.id }
        if name == "crypto-wallets" { m.lens = .wallet }
        if name == "crypto-networks" { m.lens = .network }
        if name == "crypto-usdc" { m.drill = "t:USDC" }
        if name == "crypto-price" { m.lens = .wallet; m.pricing = m.rows.max { $0.value < $1.value }?.token }
        if name == "crypto-newwallet" { m.lens = .wallet; m.addingWallet = true }
        if name == "crypto-color" {
            m.drill = m.slices.first?.id
            if let t = m.slices.first?.token { m.editingColor = .token(t) }
        }
        if name == "crypto-edit" { m.lens = .wallet; m.editingWallet = store.orderedWallets.first?.id }
        if name == "crypto-network" { m.lens = .network; m.drill = m.slices.dropFirst().first?.id }
        return m
    }

    private static func transactionsModel(_ name: String, _ store: SpendingStore) -> TransactionsModel {
        let m = TransactionsModel()
        if name == "transactions-edit" {
            m.editing = store.transactions.last { $0.displayName == "Mr. Kale" }?.id
            m.editStartsAllLikeThis = true
        }
        return m
    }

    static var requestedDirectory: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

extension SnapshotRenderer {
    static let sampleUpdate = UpdateInfo(
        version: "0.2.1", notes: "Updates fetch ahead and install from the Bookkeeper pill.",
        history: [UpdateNote(version: "0.2.1", notes: "Updates fetch ahead and install from the Bookkeeper pill."),
                  UpdateNote(version: "0.2.0", notes: "Updates install faster.")])
}

extension SnapshotRenderer {
    static let sampleFacts = ProblemReport.Facts(
        version: "0.1.1", macOS: "15.1.0", arch: "arm64", theme: "light", torOn: true, wallets: 3, banks: 2,
        logLines: ["12:01:03 launch 0.1.1", "12:01:04 tor starting", "12:01:19 tor ready",
                   "12:01:20 prices fetched 41 tokens", "12:02:44 save failed: disk full"],
        note: "The chart stayed empty after I added a wallet.")
}
