import SwiftUI

/// Profile (in the settings sheet): the country and nickname the Filter Market shows with the looks you share. Nothing is asked
/// when the app opens; the nickname is checked again when a look is shared. Without an account yet, what is chosen here waits for
/// the first use of the market. A blank nickname leaves one from us.
struct ProfileView: View {
    @Bindable var model: EditorModel
    @State private var nickname = ""
    @State private var country = "US"
    @State private var problem: String?
    @State private var saved = false

    private var live: NameRules.Problem? { nickname.isEmpty ? nil : NameRules.nicknameProblem(nickname) }
    private var waitUntil: Int { model.market.me?.nicknameChangeableAt ?? 0 }
    private var locked: Bool { waitUntil > Int(Date().timeIntervalSince1970) }

    var body: some View {
        Form {
            Section {
                TextField("Leave blank for one from us", text: $nickname)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .disabled(locked)
                    .accessibilityIdentifier("bokki.filter.profile.nickname")
                CountryPicker(country: $country)
                    .accessibilityIdentifier("bokki.filter.profile.country")
            } header: {
                Text("Shown on the Filter Market")
            } footer: {
                Text(footer).foregroundStyle(live == nil && problem == nil ? Style.faded : Style.rose)
            }
            Section {
                Button("Save") {
                    Task {
                        problem = await model.saveProfile(nickname: nickname, country: country)
                        saved = problem == nil
                    }
                }
                .disabled(live != nil || model.market.busy)
                .accessibilityIdentifier("bokki.filter.profile.save")
            } footer: {
                if saved { Text("Saved.").accessibilityIdentifier("bokki.filter.profile.saved") }
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: nickname) { saved = false; problem = nil }
        .task {
            // What is known now fills the fields at once; what the account says a moment later fills only a field not touched.
            let first = (model.profileNickname, model.market.me?.country ?? model.accountCountry)
            nickname = first.0
            country = first.1
            await model.refreshMarketAccount()
            if nickname == first.0 { nickname = model.profileNickname }
            if country == first.1 { country = model.market.me?.country ?? model.accountCountry }
        }
    }

    private var footer: String {
        if let live { return live.message }
        if let problem { return problem }
        if locked { return "You can change your nickname again on \(Date(timeIntervalSince1970: TimeInterval(waitUntil)).formatted(date: .abbreviated, time: .omitted))." }
        return "3 to 16 English letters, numbers, _ and . Looks you share show your country's flag and this nickname."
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
        .background(.white, in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
        .hairline(RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
    }
}
