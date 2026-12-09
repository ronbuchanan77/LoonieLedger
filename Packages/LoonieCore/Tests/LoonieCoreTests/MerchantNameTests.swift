import Testing
import LoonieCore

@Suite("Cleaned merchant names")
struct MerchantNameTests {
    @Test(arguments: [
        ("LOBLAWS #1032 TORONTO ON", "Loblaws"),
        ("POS Purchase LOBLAWS #1032", "Loblaws"),
        ("Bill Payment ROGERS WIRELESS", "Rogers Wireless"),
        ("SQ *THE WREN BISTRO", "The Wren Bistro"),
        ("TST* PAI NORTHERN THAI", "Pai Northern Thai"),
        ("AMZN MKTP CA*2K4L19", "Amazon.ca"),
        ("TIM HORTONS #2214", "Tim Hortons"),
        ("STARBUCKS 04512 TORONTO", "Starbucks"),
        ("PETRO-CANADA 0317", "Petro-Canada"),
        ("COSTCO WHOLESALE W535", "Costco Wholesale"),
        ("NOFRILLS SAM'S #3611", "Nofrills Sam's"),
        ("FARM BOY #27 TORONTO", "Farm Boy"),
        ("IKEA ETOBICOKE", "IKEA"),
        ("UBER *TRIP HELP.UBER.COM", "Uber"),
        ("UBER EATS PENDING", "Uber Eats"),
        ("DOORDASH*DASHPASS", "DoorDash"),
        ("AIRBNB * HMQ2X8", "Airbnb"),
        ("NETFLIX.COM", "Netflix"),
        ("APPLE.COM/BILL", "Apple"),
        ("SPOTIFY P1A2B3C4", "Spotify"),
        ("ROGERS ******9921 PAP", "Rogers"),
        ("HYDRO ONE NETWORKS PAP", "Hydro One Networks"),
        ("SHOPPERS DRUG MART #0841", "Shoppers Drug Mart"),
        ("A&W #4410 VANCOUVER BC", "A&W"),
        ("PAYPAL *8823", "PayPal"),
        ("WINNERS #2011 MISSISSAUGA ON", "Winners"),
        ("7-ELEVEN 33021", "7-Eleven"),
    ])
    func theMerchantNameIsCleanedFromTheBankDescription(raw: String, merchant: String) throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importPurchases([raw])

        let listed = try tracker.transaction(raw)
        #expect(listed.merchantName == merchant)
        #expect(listed.rawDescription == raw)
    }
}
