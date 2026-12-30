import Testing
@testable import AppleCore

struct NextOfferTests {
    @Test func theCardComesWithTheCreditsOrForTheLastSeconds() {
        #expect(NextOffer.showAt(duration: 1440, credits: nil) == 1410)
        #expect(NextOffer.showAt(duration: 300, credits: nil) == 280)
        #expect(NextOffer.showAt(duration: 60, credits: nil) == 48)
        #expect(NextOffer.showAt(duration: 40, credits: nil) == nil)
        #expect(NextOffer.showAt(duration: .infinity, credits: nil) == nil)
        #expect(NextOffer.showAt(duration: 1440, credits: 1330) == 1330)
        #expect(NextOffer.showAt(duration: 1440, credits: 90) == 1410, "An opening's mark is no ending")
        #expect(NextOffer.showAt(duration: 1440, credits: 1438) == 1410)
        let chapters: [JSONValue] = [.object(["StartPositionTicks": .number(0)]), .object(["MarkerType": .string("CreditsStart"), "StartPositionTicks": .number(13_300_000_000)])]
        #expect(NextOffer.credits(chapters) == 1330)
        #expect(NextOffer.credits(Array(chapters.prefix(1))) == nil)
        #expect(NextOffer.credits(nil) == nil)
    }

    @Test func itCountsOnlyWhereTheNextEpisodeStartsByItself() {
        var offer = NextOffer()
        func look(_ position: Double, next: Bool = true, automatic: Bool = false, rate: Double = 1) -> NextOffer.Card? {
            offer.look(position: position, duration: 1440, credits: nil, rate: rate, hasNext: next, automatic: automatic)
        }
        #expect(look(1409) == nil)
        #expect(look(1410) == .init(seconds: nil))
        #expect(look(1420, next: false) == nil)
        #expect(look(1420, automatic: true) == .init(seconds: 20))
        #expect(look(1420, automatic: true, rate: 2) == .init(seconds: 10))
        #expect(look(1441, automatic: true) == .init(seconds: 0))
    }

    @Test func aRefusalHoldsUntilTheViewerGoesBackBeforeTheCard() {
        var offer = NextOffer()
        func look(_ position: Double) -> NextOffer.Card? { offer.look(position: position, duration: 1440, credits: nil, rate: 1, hasNext: true, automatic: true) }
        #expect(look(1415) != nil)
        offer.dismiss()
        #expect(look(1416) == nil); #expect(offer.dismissed)
        #expect(look(1409.5) == nil); #expect(offer.dismissed, "A jump inside the last second is not going back")
        #expect(look(1300) == nil); #expect(!offer.dismissed)
        #expect(look(1412) != nil)
    }
}
