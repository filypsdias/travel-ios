import Foundation

/// GET /api/trips/:id/review: what happened on the trip, frozen when the review was made, plus the AI's words.
/// While there's no review yet only `status`, `ended` and `regenerationsLeft` come back.
public struct TripReview: Codable, Sendable, Hashable {
    /// "none", "ready", or "failed" (the facts are saved, the AI's words aren't).
    public var status: String
    public var ended: Bool
    public var regenerationsLeft: Int
    public var version: Int?
    public var generatedAt: String?
    public var lang: String?
    public var error: String?
    public var trip: Trip?
    public var stats: Stats?
    public var route: [Stop]?
    public var flightRoute: [String]?
    public var days: [Day]?
    public var photos: Photos?
    public var money: Money?
    public var people: [Person]?
    public var ai: AI?
    /// What there is to write from (nil from an older server).
    public var available: Available?

    public struct Available: Codable, Sendable, Hashable {
        public var days: Int
        public var photos: Int
        public var expenses: Int
        public var notes: Int
        public var children: Int
    }

    public struct Trip: Codable, Sendable, Hashable {
        public var title: String
        public var destinations: String?
        public var startDate: String?
        public var endDate: String?
    }
    public struct Stats: Codable, Sendable, Hashable {
        public var days: Int
        public var cities: Int
        /// Straight-line kilometres between the stops and flights, so an estimate.
        public var kmEst: Int
        public var flights: Int
        public var nights: Int
        public var places: Int
        public var photos: Int
    }
    public struct Stop: Codable, Sendable, Hashable {
        public var name: String
        public var lat: Double?
        public var lng: Double?
        public var nights: Int?
        public var from: String?
        public var to: String?
    }
    public struct Day: Codable, Sendable, Hashable {
        public var date: String
        public var place: String?
        public var title: String?
        public var highlights: [String]
        public var photoId: Int?
    }
    public struct Photos: Codable, Sendable, Hashable {
        public var count: Int
        public var top: [Int]
    }
    public struct Money: Codable, Sendable, Hashable {
        public var currency: String
        public var total: Double
        public var budget: Double?
        public var byCategory: [Category]
        public var perDay: Double?
        public var topExpense: Expense?
        public var split: Bool
        public var topPayer: Payer?
        public var settled: Bool?
        public var settlements: Int
        public var transfers: [Transfer]

        public struct Category: Codable, Sendable, Hashable { public var id: String; public var spent: Double }
        public struct Expense: Codable, Sendable, Hashable { public var title: String; public var amount: Double; public var date: String? }
        public struct Payer: Codable, Sendable, Hashable { public var name: String; public var paid: Double }
        public struct Transfer: Codable, Sendable, Hashable { public var from: String; public var to: String; public var amount: Double }
    }
    public struct Person: Codable, Sendable, Hashable {
        public var id: Int
        public var name: String
        public var child: Bool
    }
    public struct AI: Codable, Sendable, Hashable {
        public var summary: String
        public var highlights: [String]
        public var days: [DayLine]
        public var kids: [Kid]

        public struct DayLine: Codable, Sendable, Hashable { public var date: String; public var title: String?; public var line: String? }
        public struct Kid: Codable, Sendable, Hashable { public var name: String; public var moments: [String] }
    }
}
