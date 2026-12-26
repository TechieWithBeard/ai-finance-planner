import Foundation

/// Keyword based merchant → category classifier (fast, offline, used before/without the LLM).
nonisolated enum MerchantClassifier {
    private static let rules: [(SpendCategory, [String])] = [
        (.food, ["swiggy", "zomato", "restaurant", "cafe", "coffee", "starbucks", "dominos", "domino's", "pizza",
                 "mcdonald", "kfc", "burger", "subway", "eatclub", "biryani", "bakery", "chaayos", "haldiram",
                 "dining", "food", "kitchen", "dhaba", "hotel saravana", "barbeque"]),
        (.groceries, ["bigbasket", "blinkit", "zepto", "instamart", "dmart", "d-mart", "reliance fresh",
                      "more retail", "grofers", "jiomart", "nature's basket", "spencer", "supermarket", "kirana",
                      "grocery", "grocer", "mart", "fresh"]),
        (.transport, ["uber", "ola", "rapido", "metro", "irctc", "redbus", "namma yatri", "blusmart", "fastag",
                      "parking", "toll", "railway", "bmtc", "best bus"]),
        (.fuel, ["petrol", "fuel", "hpcl", "bpcl", "indian oil", "iocl", "shell", "nayara", "diesel", "filling station"]),
        (.shopping, ["amazon", "flipkart", "myntra", "ajio", "meesho", "nykaa", "tata cliq", "croma", "reliance digital",
                     "decathlon", "ikea", "lifestyle", "westside", "zara", "h&m", "uniqlo", "apple store", "mall"]),
        (.bills, ["airtel", "jio", "vodafone", "vi ", "bsnl", "electricity", "bescom", "tata power", "adani",
                  "msedcl", "water", "gas", "broadband", "act fibernet", "recharge", "postpaid", "dth", "tata play",
                  "insurance", "lic", "emi", "credit card bill", "bill pay", "billdesk"]),
        (.rent, ["rent", "nobroker", "housing", "landlord", "maintenance", "society"]),
        (.entertainment, ["netflix", "spotify", "hotstar", "prime video", "youtube", "bookmyshow", "pvr", "inox",
                          "steam", "playstation", "sonyliv", "zee5", "apple.com/bill", "apple services", "gaana"]),
        (.health, ["apollo", "pharmeasy", "1mg", "netmeds", "medplus", "hospital", "clinic", "pharmacy",
                   "chemist", "diagnostic", "lab", "practo", "cult.fit", "cultfit", "gym"]),
        (.travel, ["makemytrip", "goibibo", "cleartrip", "yatra", "indigo", "air india", "vistara", "akasa",
                   "spicejet", "oyo", "airbnb", "booking.com", "agoda", "ixigo", "taj", "marriott"]),
        (.education, ["udemy", "coursera", "byju", "unacademy", "school", "college", "university", "tuition", "books"]),
    ]

    static func classify(_ text: String) -> SpendCategory? {
        let s = " " + text.lowercased() + " "
        for (category, keywords) in rules where keywords.contains(where: { s.contains($0) }) {
            return category
        }
        return nil
    }
}
