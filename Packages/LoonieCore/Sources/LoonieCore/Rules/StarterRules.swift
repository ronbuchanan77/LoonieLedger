/// The Rules the app adds once, on first launch (see the `starterRules`
/// migration). After that each is an ordinary Rule the user can edit, reorder
/// or delete; app updates never change them. `key` is stable forever so
/// "Add back Starter Rules" can tell which ones the user deleted.
///
/// Order matters: more specific merchants come before broader ones
/// (Uber Eats in Dining before Uber in Transit, Canadian Tire Gas+ in Transit
/// before Canadian Tire in Shopping, Amazon Prime in Subscriptions before
/// Amazon in Shopping).
enum StarterRules {
    struct Starter: Sendable {
        var key: String
        var draft: RuleDraft
    }

    static let all: [Starter] = [
        Starter(key: "card-payments", draft: RuleDraft(
            name: "Card payments are Transfers",
            match: .any,
            conditions: [
                .kind(isAnyOf: [.cardPayment]),
                .rawDescription(.contains(["CREDIT CARD/LOC PAY", "PAYMENT FROM -", "PAYMENT - THANK YOU", "PAYMENT THANK YOU"])),
            ],
            actions: RuleActions(categoryID: Category.transferID),
            stopsProcessing: true
        )),
        Starter(key: "cash-back", draft: RuleDraft(
            name: "Cash Back",
            conditions: [.kind(isAnyOf: [.cashBack])],
            actions: RuleActions(categoryID: Category.transferID, addTags: ["cash-back"]),
            stopsProcessing: true
        )),
        merchants("subscriptions", "Subscriptions merchants", category: "subscriptions", tags: ["recurring"],
                  startingWith: ["Netflix", "Spotify", "Disney Plus", "Disney+", "Crave", "Amazon Prime", "Prime Video",
                                 "YouTube Premium", "Google Storage", "Google One", "Microsoft 365", "Xbox Game Pass",
                                 "PlayStation Network", "Adobe", "Audible", "Patreon", "Dropbox", "Paramount+", "iCloud",
                                 "Apple Music", "Apple TV", "Sirius XM", "SiriusXM", "The Globe and Mail", "Toronto Star"],
                  orRawContaining: ["APPLE.COM/BILL"]),
        merchants("dining", "Dining merchants", category: "dining",
                  startingWith: ["Tim Hortons", "Starbucks", "McDonald's", "Mcdonalds", "A&W", "Subway", "Pizza Pizza",
                                 "Pizza Hut", "Domino's", "Dominos", "Little Caesars", "Uber Eats", "DoorDash",
                                 "SkipTheDishes", "Skip The Dishes", "Second Cup", "Harvey's", "Swiss Chalet",
                                 "Boston Pizza", "The Keg", "Freshii", "Chipotle", "Mary Brown's", "Popeyes", "Wendy's",
                                 "Burger King", "Osmow's", "Pita Pit", "Booster Juice", "Montana's", "Kelseys",
                                 "East Side Mario's", "Earls", "Cactus Club", "Jack Astor's", "Milestones",
                                 "St-Hubert", "Chuck's Roadhouse", "Dairy Queen", "Panago", "Quesada", "Mucho Burrito"],
                  isAnyOf: ["KFC", "Cora"]),
        merchants("transit", "Transit merchants", category: "transit",
                  startingWith: ["Presto", "Uber", "Lyft", "Petro-Canada", "Petro Canada", "Esso", "Ultramar", "Pioneer",
                                 "Husky", "Chevron", "Canadian Tire Gas", "Costco Gas", "Metrolinx", "GO Transit",
                                 "TTC", "OC Transpo", "Translink", "Compass", "Green P", "Impark", "Indigo Park",
                                 "Honk Mobile", "407 ETR", "Communauto", "Evo Car Share"],
                  isAnyOf: ["Shell", "STM", "Mobil"]),
        merchants("groceries", "Groceries merchants", category: "groceries",
                  startingWith: ["Loblaws", "No Frills", "Nofrills", "Sobeys", "Food Basics", "FreshCo", "Farm Boy",
                                 "Costco", "Real Canadian Superstore", "Superstore", "Fortinos", "Zehrs", "Safeway",
                                 "Save-On-Foods", "Provigo", "T&T", "Longo's", "Longos", "Whole Foods", "Your Independent",
                                 "Valu-Mart", "Bulk Barn", "Foodland", "Co-op Food", "Thrifty Foods", "Pusateri's",
                                 "Adonis", "Instacart"],
                  isAnyOf: ["Metro", "IGA", "Maxi", "Independent"]),
        merchants("health", "Health merchants", category: "health",
                  startingWith: ["Shoppers Drug Mart", "Rexall", "Jean Coutu", "Pharmasave", "London Drugs", "Lawtons",
                                 "Guardian Pharmacy", "Uniprix", "Familiprix", "Proxim", "LifeLabs", "Dynacare"],
                  orMerchantContaining: ["Dental", "Pharmacy", "Physio", "Optometr", "Medical", "Clinic", "Chiropract"]),
        merchants("utilities", "Utilities merchants", category: "utilities",
                  startingWith: ["Hydro One", "Toronto Hydro", "Hydro Ottawa", "Alectra", "Enbridge", "BC Hydro",
                                 "Hydro-Quebec", "Hydro-Québec", "Hydro Quebec", "FortisBC", "Fortis", "Epcor", "Enmax",
                                 "Atco", "SaskPower", "SaskEnergy", "Manitoba Hydro", "Nova Scotia Power", "NB Power",
                                 "Rogers", "Bell Canada", "Bell Mobility", "Telus", "Fido", "Koodo", "Virgin Plus",
                                 "Virgin Mobile", "Freedom Mobile", "Videotron", "Vidéotron", "Public Mobile", "Chatr",
                                 "Teksavvy", "Eastlink", "Cogeco", "Reliance Home Comfort"],
                  isAnyOf: ["Bell", "Shaw"]),
        merchants("housing", "Housing merchants", category: "housing",
                  startingWith: ["Square One", "Intact Insurance", "Belairdirect", "The Co-operators", "Desjardins Insurance",
                                 "TD Insurance", "Aviva", "Sonnet"],
                  orRawContaining: ["MORTGAGE", "PROPERTY TAX", "CONDO FEE", "TENANT INS"]),
        merchants("travel", "Travel merchants", category: "travel",
                  startingWith: ["Air Canada", "WestJet", "Porter", "Flair", "Air Transat", "Via Rail", "Airbnb", "Expedia",
                                 "Booking.com", "Hotels.com", "Marriott", "Hilton", "Fairmont", "Westin", "Sheraton",
                                 "Holiday Inn", "Best Western", "Hyatt", "Delta Hotels", "Parks Canada", "Enterprise Rent",
                                 "Avis", "Hertz", "National Car", "Air North", "Sunwing"]),
        merchants("shopping", "Shopping merchants", category: "shopping",
                  startingWith: ["Amazon", "Canadian Tire", "Winners", "Marshalls", "HomeSense", "IKEA", "Best Buy",
                                 "Walmart", "Home Depot", "Lowe's", "Dollarama", "Indigo", "Chapters", "Sport Chek",
                                 "Hudson's Bay", "Simons", "Staples", "Old Navy", "H&M", "Uniqlo", "Roots", "Lululemon",
                                 "Mark's", "Giant Tiger", "Structube", "Sephora", "Apple Store", "Value Village",
                                 "Mountain Equipment", "Princess Auto", "Michaels", "Toys R Us", "EB Games",
                                 "Aritzia", "Zara", "Etsy", "eBay"],
                  isAnyOf: ["Gap", "Bay", "Rona", "MEC"]),
    ]

    /// One Rule per default Category: its common Canadian merchants.
    private static func merchants(
        _ key: String,
        _ name: String,
        category: String,
        tags: [String] = [],
        startingWith prefixes: [String],
        isAnyOf exactNames: [String] = [],
        orMerchantContaining fragments: [String] = [],
        orRawContaining rawFragments: [String] = []
    ) -> Starter {
        var conditions: [RuleCondition] = [.merchantName(.startsWith(prefixes))]
        if !exactNames.isEmpty { conditions.append(.merchantName(.isAnyOf(exactNames))) }
        if !fragments.isEmpty { conditions.append(.merchantName(.contains(fragments))) }
        if !rawFragments.isEmpty { conditions.append(.rawDescription(.contains(rawFragments))) }
        return Starter(key: key, draft: RuleDraft(
            name: name,
            match: .any,
            conditions: conditions,
            actions: RuleActions(categoryID: category, addTags: tags)
        ))
    }
}
