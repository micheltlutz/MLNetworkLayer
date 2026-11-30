import Foundation

struct MockUser: Codable, Equatable, Sendable {
    let id: Int
    let name: String
    let email: String
}
