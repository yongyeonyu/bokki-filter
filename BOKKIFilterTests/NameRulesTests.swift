import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// The same cases the server's tests read (Shared/tests/name-cases.json), so the app and the server agree.
struct NameRulesTests {
    private struct Cases: Decodable {
        let nickname: [[String]]
        let registration: [[String]]
    }

    private func cases() throws -> Cases {
        let bundle = Bundle(for: BundleToken.self)
        let url = try #require(bundle.url(forResource: "name-cases", withExtension: "json"))
        return try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
    }

    @Test func theWordsAreBundled() {
        #expect(NameRules.Words.shared.anywhere.count > 1000)
        #expect(NameRules.Words.shared.whole.contains("ass"))
    }

    @Test func everySharedNicknameCase() throws {
        for pair in try cases().nickname {
            #expect(NameRules.nicknameProblem(pair[0])?.rawValue ?? "ok" == pair[1], "\(pair[0].debugDescription)")
        }
    }

    @Test func everySharedRegisteredNameCase() throws {
        for pair in try cases().registration {
            #expect(NameRules.registrationProblem(pair[0])?.rawValue ?? "ok" == pair[1], "\(pair[0].debugDescription)")
        }
    }

    @Test func everyProblemSaysWhatToDoInEnglish() {
        for problem in NameRules.Problem.allCases {
            #expect(!problem.message.isEmpty)
            #expect(problem.message.unicodeScalars.allSatisfy { $0.isASCII })
        }
    }

    @Test func nicknamesAreOnePerSpelling() {
        #expect(NameRules.nicknameKey("U_MO_C") == NameRules.nicknameKey("u_mo_c"))
    }

    @Test func registeredNamesKeepOneSpaceBetweenWords() {
        #expect(NameRules.tidied("  Seoul   night ") == "Seoul night")
    }

    @Test func brokenWordsAreNoWords() {
        let words = NameRules.Words(data: Data("{\"version\": 9}".utf8))
        #expect(words.anywhere.isEmpty)
    }
}

struct CityNamesTests {
    @Test func theCitiesAreBundledLargestFirst() throws {
        let all = CityNames.all
        #expect(all.count > 5000)
        let first = try #require(all.first), last = try #require(all.last)
        #expect(first.population >= last.population)
        #expect(all.allSatisfy { $0.name.unicodeScalars.allSatisfy { $0.isASCII } })
    }

    @Test func aSeoulEditIsOfferedKoreanCitiesTheAppHasNoLookFor() {
        let choices = CityNames.choices(country: "KR", taken: ["Seoul", "Jeju"]).map(\.name)
        #expect(!choices.contains("Seoul"))
        #expect(Array(choices.prefix(4)) == ["Busan", "Incheon", "Daegu", "Daejeon"])
    }

    @Test func aCityThePersonAlreadyUsedIsNotOfferedAgain() {
        let choices = CityNames.choices(country: "kr", taken: ["seoul", "BUSAN"]).map(\.name)
        #expect(choices.first == "Incheon")
    }

    @Test func flagsAndCountriesGoBothWays() {
        #expect(CityNames.country(ofFlag: "🇰🇷") == "KR")
        #expect(CityNames.flag(for: "jp") == "🇯🇵")
        #expect(CityNames.country(ofFlag: "K") == nil)
        #expect(CityNames.flag(for: "K1").isEmpty)
        #expect(CityNames.countryName("KR") == "South Korea")
    }

    @Test func everyCityLookHasACountry() {
        for look in FilterEngine.loadLooks() where look.id.hasPrefix("shotguide-") {
            let flag = CameraLUTPresets.flag(forIdentifier: look.id)
            #expect(flag.flatMap(CityNames.country(ofFlag:)) != nil, "\(look.id)")
        }
    }

    @Test func aBrokenRowIsLeftOut() {
        let data = Data(#"{"cities":[[1,"Daegu","KR",2566540],[2,"","KR",1],["x","Busan","KR",3],[3,"Ulsan","KOR",1]]}"#.utf8)
        #expect(CityNames.parse(data).map(\.name) == ["Daegu"])
    }
}

private final class BundleToken {}
