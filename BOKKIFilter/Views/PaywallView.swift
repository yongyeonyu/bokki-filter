import StoreKit
import SwiftUI

/// The one sheet that stands in for saving and sharing once the trial has not been started or has ended.
struct PaywallView: View {
    let store: Store
    /// Why the photo being saved needs PRO, when only its PRO effects hold it back ("The cut-out on this photo is part of PRO.").
    var proNote: String? = nil
    /// "Save Without PRO Effects": saves that photo with the mark and without them (대표 2026-11-29). Nil hides the button.
    var saveWithoutPro: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    /// The button the person pressed; only it shows the spinner while the App Store works.
    @State private var pressed: PurchaseButton?
    @State private var redeeming = false

    /// The trial is offered only to someone who has never started it; an ended trial offers the unlock alone.
    private var starting: Bool { store.access == .notStarted }
    private var ended: Bool { store.access == .expired }
    /// Before the App Store has answered: neither offer is shown yet, since either could be wrong.
    private var checking: Bool { store.access == .unknown }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Style.dawn.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    BokkiMark(size: 84).padding(.top, 36)
                    Text(ended ? "Your free trial has ended" : "Save your filtered photos and videos")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(Style.ink)
                        .multilineTextAlignment(.center)
                        .padding(.top, 20)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("bokki.filter.paywall.title")
                    if let proNote {
                        Text(proNote)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(Style.ink)
                            .multilineTextAlignment(.center)
                            .padding(.top, 12)
                            .accessibilityIdentifier("bokki.filter.paywall.pronote")
                    }
                    Text("Unlock saving and sharing of filtered photos and videos, batch export and colour chart correction. One-time purchase. No subscription.")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Style.faded)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                        .accessibilityIdentifier("bokki.filter.paywall.summary")
                    if ended {
                        Text("You can keep importing, previewing and adjusting looks.")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.faded)
                            .multilineTextAlignment(.center)
                            .padding(.top, 8)
                    }
                    buttons.padding(.top, 28)
                    if let message = store.errorMessage {
                        Text(message)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.ink)
                            .multilineTextAlignment(.center)
                            .padding(.top, 14)
                            .accessibilityIdentifier("bokki.filter.paywall.error")
                    }
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Style.ink)
                    .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .hoverEffect(.highlight)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("bokki.filter.paywall.close")
            .padding(.trailing, 8)
            .padding(.top, 4)
        }
        .preferredColorScheme(.light)
        .interactiveDismissDisabled(store.busy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.paywall")
        .onChange(of: store.canExport) { _, allowed in if allowed { dismiss() } }
        .offerCodeRedemption(isPresented: $redeeming) { result in
            Task { await store.codeRedemptionEnded(result) }
        }
        .task {
            store.errorMessage = nil
            if checking { await store.refreshEntitlements() }
            if store.unlockProduct == nil, !store.loadingProducts { await store.loadProducts() }
        }
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 12) {
            if checking {
                VStack(spacing: 8) {
                    ProgressView().tint(Style.ink)
                    Text("Checking…")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Style.faded)
                }
                .frame(minHeight: 58)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bokki.filter.paywall.checking")
            } else if store.loadingProducts && store.unlockProduct == nil {
                ProgressView().tint(Style.ink).frame(minHeight: 58)
                    .accessibilityIdentifier("bokki.filter.paywall.loading")
            } else if store.unlockProduct == nil && store.trialProduct == nil {
                action("Try Again", primary: true, id: .retry) { await store.loadProducts() }
            } else {
                if starting {
                    action("Start 7-Day Free Trial", primary: true, id: .trial) { await store.startTrial() }
                    Text(trialNote)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Style.faded)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("bokki.filter.paywall.trialnote")
                    action(unlockTitle, primary: false, id: .unlock) { await store.buyUnlock() }
                } else {
                    action(unlockTitle, primary: true, id: .unlock) { await store.buyUnlock() }
                }
            }
            if let saveWithoutPro, !checking {
                Button {
                    // The model closes the sheet itself, and the save goes ahead when it has closed.
                    saveWithoutPro()
                } label: {
                    VStack(spacing: 2) {
                        Text("Save Without PRO Effects")
                            .font(.system(.headline, design: .rounded))
                        Text("With the small watermark")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.faded)
                    }
                    .foregroundStyle(Style.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .padding(.horizontal, 12)
                    .overlay(Capsule().strokeBorder(Style.ink.opacity(0.25), lineWidth: 1))
                    .contentShape(Capsule())
                }
                .disabled(store.busy)
                .hoverEffect(.lift)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bokki.filter.paywall.withoutpro")
            }
            Button {
                pressed = nil
                Task { await store.restore() }
            } label: {
                Text("Restore Purchases")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Style.ink)
                    .frame(minHeight: 44)
            }
            .disabled(store.busy)
            .hoverEffect(.highlight)
            .accessibilityIdentifier("bokki.filter.paywall.restore")
            Button {
                store.errorMessage = nil
                redeeming = true
            } label: {
                Text("Redeem Code")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Style.ink)
                    .frame(minHeight: 44)
            }
            .disabled(store.busy)
            .hoverEffect(.highlight)
            .accessibilityIdentifier("bokki.filter.paywall.redeem")
            legalLinks
        }
    }

    /// App Review expects the privacy policy and terms to be reachable from the purchase screen.
    private var legalLinks: some View {
        HStack(spacing: 16) {
            Link("Privacy Policy", destination: AppLinks.privacy)
                .accessibilityIdentifier("bokki.filter.paywall.privacy")
            Link("Terms of Use", destination: AppLinks.terms)
                .accessibilityIdentifier("bokki.filter.paywall.terms")
            Link("Support", destination: AppLinks.support)
                .accessibilityIdentifier("bokki.filter.paywall.support")
        }
        .font(.system(.footnote, design: .rounded))
        .foregroundStyle(Style.ink.opacity(0.6))
        .frame(minHeight: 44)
    }

    private var trialNote: String {
        "\(PurchaseButton.trialConfirmNote) \(afterTrialNote)"
    }

    private var afterTrialNote: String {
        guard let price = store.unlockProduct?.displayPrice else {
            return "Free for 7 days. After that, previews stay free and a single photo saves with a small watermark; the rest needs a one-time unlock."
        }
        return "Free for 7 days. After that, previews stay free and a single photo saves with a small watermark; the rest needs a one-time unlock for \(price)."
    }

    /// The price comes from the App Store in the person's currency; there is no hard-coded amount.
    private var unlockTitle: String {
        guard let price = store.unlockProduct?.displayPrice else { return "Unlock" }
        return "Unlock for \(price)"
    }

    private func action(_ title: String, primary: Bool, id: PurchaseButton, run: @escaping () async -> Void) -> some View {
        let spins = id.spins(pressed: pressed, busy: store.busy)
        return Button {
            pressed = id
            Task { await run() }
        } label: {
            ZStack {
                Text(title).opacity(spins ? 0 : 1)
                if spins { ProgressView().tint(primary ? .white : Style.ink) }
            }
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(primary ? Color.white : Style.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.horizontal, 12)
            .background(primary ? Style.ink : Color.white, in: Capsule())
            .overlay(Capsule().strokeBorder(primary ? Color.clear : Style.hairline, lineWidth: 1))
        }
        .disabled(store.busy)
        .hoverEffect(.lift)
        .accessibilityIdentifier("bokki.filter.paywall.\(id.rawValue)")
    }
}

/// Public pages on bokkiyaw.com, and Apple's standard licence agreement used as the terms.
enum AppLinks {
    static let privacy = URL(string: "https://bokkiyaw.com/privacy/filter/")!
    static let support = URL(string: "https://bokkiyaw.com/support/filter/")!
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
