import StoreKit
import SwiftUI

/// One purchase from the App Store's record for this Apple Account.
struct PurchaseRecord: Identifiable, Equatable, Sendable {
    let id: UInt64
    let productID: String
    let date: Date
    let refunded: Bool

    /// The product in the person's words.
    static func title(for productID: String) -> String {
        switch productID {
        case Store.unlockID: "BOKKI Filter PRO"
        case Store.trialID: "7-Day Free Trial"
        default: "Purchase"
        }
    }

    var title: String { Self.title(for: productID) }

    /// Newest first.
    static func sorted(_ records: [PurchaseRecord]) -> [PurchaseRecord] {
        records.sorted { $0.date > $1.date }
    }
}

extension Store {
    /// Every verified purchase of this app's products, refunded ones marked.
    nonisolated static func purchaseHistory() async -> [PurchaseRecord] {
        var records: [PurchaseRecord] = []
        for await result in Transaction.all {
            guard case .verified(let transaction) = result,
                  transaction.productID == unlockID || transaction.productID == trialID else { continue }
            records.append(PurchaseRecord(id: transaction.id, productID: transaction.productID, date: transaction.purchaseDate,
                                          refunded: transaction.revocationDate != nil))
        }
        return PurchaseRecord.sorted(records)
    }
}

/// The buttons on the purchase screens that start an App Store request.
enum PurchaseButton: String, Sendable {
    case unlock, trial, retry

    /// Only the pressed button spins; the others are just disabled while the request runs.
    func spins(pressed: PurchaseButton?, busy: Bool) -> Bool {
        busy && pressed == self
    }

    /// The trial is a free App Store item, so Apple shows its own confirmation; say so before it surprises anyone.
    static let trialConfirmNote = "Apple will ask you to confirm. It's free, and nothing is charged."
}

/// The bag left of the app's name: what this account has, buying PRO, and the purchase history. Laid out like the
/// purchase screens of paid photo apps: the picture large on top, what PRO opens, one price card, one button.
struct PurchasesView: View {
    let store: Store
    /// The open picture with its look (or the bundled sample), shown large behind the title.
    var hero: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var history: [PurchaseRecord]?
    /// The button the person pressed; only it shows the spinner while the App Store works.
    @State private var pressed: PurchaseButton?
    @State private var redeeming = false

    static let night = Color(red: 0.06, green: 0.07, blue: 0.11)
    static let card = Color.white.opacity(0.06)
    static let gold = Color(red: 0.93, green: 0.80, blue: 0.55)
    static let soft = Color.white.opacity(0.62)

    static let benefits: [(symbol: String, title: String, detail: String)] = [
        ("camera.filters", "Every PRO city look", "Film, cinema, mono and art looks from cities around the world."),
        ("sparkles", "Light, Lens and Film", "Sun rays, flares, bokeh, glow, dust and date stamps."),
        ("lasso", "Cut-out", "Pick a person or a thing, and give the background a look of its own."),
        ("paintpalette", "Colour editor", "Tune any look and keep it under a city name."),
        ("square.stack.3d.up", "Batch and video", "Whole albums and movies, at full quality, without the mark."),
    ]

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Self.night.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    header
                    VStack(alignment: .leading, spacing: 26) {
                        if store.access == .unlocked { statusCard } else { benefitList; offer }
                        if case .trial = store.access { statusCard }
                        historyCard
                        footer
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 34)
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .ignoresSafeArea(edges: .top)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(.black.opacity(0.45)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("bokki.filter.purchases.done")
            .padding(.trailing, 10)
            .padding(.top, 8)
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(store.busy)
        .task {
            store.errorMessage = nil
            if store.unlockProduct == nil, !store.loadingProducts { await store.loadProducts() }
            await reload()
        }
        .onChange(of: store.access) { Task { await reload() } }
        .offerCodeRedemption(isPresented: $redeeming) { result in
            Task { await store.codeRedemptionEnded(result); await reload() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.purchases")
    }

    // MARK: Parts

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let hero {
                    FilledImage(image: hero)
                } else {
                    Style.dawn
                }
            }
            .frame(height: 340)
            .frame(maxWidth: .infinity)
            .clipped()
            .accessibilityHidden(true)
            LinearGradient(colors: [.clear, Self.night.opacity(0.55), Self.night], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    BokkiMark(size: 26)
                    Text("PRO")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(Self.night)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Self.gold))
                }
                Text(store.access == .unlocked ? "You have BOKKI Filter PRO" : "BOKKI Filter PRO")
                    .font(.system(size: 34, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text("Every look. Every tool. Yours for good.")
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(Self.soft)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .frame(height: 340)
    }

    private var benefitList: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Self.benefits, id: \.title) { benefit in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: benefit.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Self.gold)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Self.gold.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(benefit.title).font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(.white)
                        Text(benefit.detail).font(.system(.footnote, design: .rounded)).foregroundStyle(Self.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 6)
    }

    /// One price card and the button under it; the trial as the quieter choice while it has not been used.
    @ViewBuilder private var offer: some View {
        VStack(spacing: 14) {
            if store.loadingProducts && store.unlockProduct == nil {
                ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 120)
            } else if store.unlockProduct == nil && store.trialProduct == nil {
                Text("The App Store can't be reached right now.").font(.footnote).foregroundStyle(Self.soft)
                Button("Try Again") { Task { await store.loadProducts() } }.tint(Self.gold)
            } else {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Lifetime").font(.system(.headline, design: .rounded)).foregroundStyle(.white)
                        Text("One-time purchase. No subscription.").font(.system(.footnote, design: .rounded)).foregroundStyle(Self.soft)
                    }
                    Spacer(minLength: 12)
                    // The price comes from the App Store in the person's currency.
                    if let price = store.unlockProduct?.displayPrice {
                        Text(price).font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: Style.Radius.large).fill(Self.card))
                .overlay(RoundedRectangle(cornerRadius: Style.Radius.large).strokeBorder(Self.gold, lineWidth: 1.5))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bokki.filter.purchases.status")
                let unlockSpins = PurchaseButton.unlock.spins(pressed: pressed, busy: store.busy)
                Button {
                    pressed = .unlock
                    Task { await store.buyUnlock() }
                } label: {
                    ZStack {
                        Text("Unlock PRO").opacity(unlockSpins ? 0 : 1)
                        if unlockSpins { ProgressView().tint(Self.night) }
                    }
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Self.night)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(Self.gold))
                    .shadow(color: Self.gold.opacity(0.35), radius: 18, y: 8)
                }
                .disabled(store.busy)
                .accessibilityIdentifier("bokki.filter.purchases.unlock")
                if store.access == .notStarted {
                    let trialSpins = PurchaseButton.trial.spins(pressed: pressed, busy: store.busy)
                    Button {
                        pressed = .trial
                        Task { await store.startTrial() }
                    } label: {
                        ZStack {
                            Text("Try it free for 7 days").opacity(trialSpins ? 0 : 1)
                            if trialSpins { ProgressView().tint(.white) }
                        }
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .overlay(Capsule().strokeBorder(.white.opacity(0.35)))
                    }
                    .disabled(store.busy)
                    .accessibilityIdentifier("bokki.filter.purchases.trial")
                    Text(PurchaseButton.trialConfirmNote)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Self.soft)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("bokki.filter.purchases.trialconfirm")
                } else if store.access == .expired {
                    Text("Your free trial has ended.").font(.footnote).foregroundStyle(Self.soft)
                }
            }
            if let message = store.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center)
            }
        }
    }

    private var statusCard: some View {
        let status = Self.status(for: store.access)
        return HStack(spacing: 14) {
            Image(systemName: status.symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Self.gold)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title).font(.system(.headline, design: .rounded)).foregroundStyle(.white)
                Text(status.detail).font(.system(.footnote, design: .rounded)).foregroundStyle(Self.soft)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: Style.Radius.large).fill(Self.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(store.access == .unlocked ? "bokki.filter.purchases.status" : "bokki.filter.purchases.trialstatus")
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Purchase history")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1.2)
                .foregroundStyle(Self.soft)
            VStack(spacing: 0) {
                if let history {
                    if history.isEmpty {
                        Text("No purchases yet.")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Self.soft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .accessibilityIdentifier("bokki.filter.purchases.empty")
                    }
                    ForEach(Array(history.enumerated()), id: \.element.id) { index, record in
                        if index > 0 { Divider().overlay(.white.opacity(0.08)).padding(.leading, 16) }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.title).font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(.white)
                                Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(.footnote, design: .rounded)).foregroundStyle(Self.soft)
                            }
                            Spacer()
                            Text(record.refunded ? "Refunded" : "Purchased")
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .foregroundStyle(record.refunded ? Self.soft : Self.gold)
                        }
                        .padding(16)
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(16)
                }
            }
            .background(RoundedRectangle(cornerRadius: Style.Radius.large).fill(Self.card))
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            // One row while it fits; at large text the controls stack.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 22) { storeControls }
                VStack(spacing: 0) { storeControls }
            }
            .font(.system(.footnote, design: .rounded, weight: .semibold))
            .foregroundStyle(.white)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legalLinks }
                VStack(spacing: 0) { legalLinks }
            }
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Self.soft)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 44)
    }

    @ViewBuilder private var storeControls: some View {
        Button("Restore Purchases") {
            pressed = nil
            Task { await store.restore(); await reload() }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .disabled(store.busy)
        .accessibilityIdentifier("bokki.filter.purchases.restore")
        if store.access != .unlocked {
            Button("Redeem Code") {
                store.errorMessage = nil
                redeeming = true
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .disabled(store.busy)
            .accessibilityIdentifier("bokki.filter.purchases.redeem")
        }
        Link("Manage", destination: URL(string: "https://apps.apple.com/account/billing")!)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityIdentifier("bokki.filter.purchases.manage")
    }

    @ViewBuilder private var legalLinks: some View {
        Link("Privacy Policy", destination: AppLinks.privacy).frame(minHeight: 44).contentShape(Rectangle())
        Link("Terms of Use", destination: AppLinks.terms).frame(minHeight: 44).contentShape(Rectangle())
        Link("Support", destination: AppLinks.support).frame(minHeight: 44).contentShape(Rectangle())
    }

    private func reload() async {
        history = await Store.purchaseHistory()
    }

    /// What the status card says for each state.
    static func status(for access: Access) -> (symbol: String, title: String, detail: String) {
        switch access {
        case .unlocked:
            ("checkmark.seal.fill", "PRO is unlocked", "Every look and tool, for good. One-time purchase.")
        case .trial(let end):
            ("clock", "Free trial", "Ends \(end.formatted(date: .abbreviated, time: .shortened)).")
        case .expired:
            ("lock", "Free version", "Your free trial has ended.")
        case .notStarted:
            ("sparkles", "Free version", "Try every PRO look and tool free for 7 days.")
        case .unknown:
            ("hourglass", "Checking…", "Asking the App Store.")
        }
    }
}
