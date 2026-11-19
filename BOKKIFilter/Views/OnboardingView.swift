import SwiftUI

/// The first launch: a country and a nickname for the Filter Market, both changeable later. Skip keeps the phone's region and
/// a nickname from the server. Nothing else is asked; the app works the same either way.
struct OnboardingView: View {
    let done: (_ country: String, _ nickname: String?) -> Void
    @State private var country = CityNames.deviceCountry() ?? "US"
    @State private var nickname = ""
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 30.0

    private var problem: NameRules.Problem? { nickname.isEmpty ? nil : NameRules.nicknameProblem(nickname) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                BokkiMark(size: 72).frame(maxWidth: .infinity)
                Text("Your name on the Filter Market")
                    .font(.system(size: titleSize, weight: .bold, design: .rounded))
                    .foregroundStyle(Style.ink)
                Text("Looks you share show your country's flag and your nickname. You can change both later.")
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Style.faded)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Country").font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Style.ink)
                    CountryPicker(country: $country)
                        .accessibilityIdentifier("bokki.filter.onboarding.country")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nickname").font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Style.ink)
                    TextField("Leave blank for one from us", text: $nickname)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .font(.system(.body, design: .rounded))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityIdentifier("bokki.filter.onboarding.nickname")
                    Text(problem?.message ?? "3 to 16 English letters, numbers, _ and .")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(problem == nil ? Style.faded : Style.rose)
                }
                Button {
                    done(country, nickname.isEmpty ? nil : nickname)
                } label: {
                    Text("Continue")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Style.ink)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Style.yellow, in: Capsule())
                }
                .disabled(problem != nil)
                .opacity(problem != nil ? 0.5 : 1)
                .accessibilityIdentifier("bokki.filter.onboarding.continue")
                Button { done(country, nil) } label: {
                    Text("Skip").font(.system(.body, design: .rounded)).foregroundStyle(Style.faded).frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("bokki.filter.onboarding.skip")
            }
            .padding(28)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Style.paper.ignoresSafeArea())
        .accessibilityIdentifier("bokki.filter.onboarding")
    }
}

/// Every country that has cities, by its English name, with its flag.
struct CountryPicker: View {
    @Binding var country: String

    var body: some View {
        Picker("Country", selection: $country) {
            ForEach(CityNames.countries, id: \.self) { code in
                Text("\(CityNames.flag(for: code)) \(CityNames.countryName(code))").tag(code)
            }
        }
        .pickerStyle(.menu)
        .tint(Style.ink)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 6)
        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
