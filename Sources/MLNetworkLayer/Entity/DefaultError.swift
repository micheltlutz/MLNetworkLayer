import Foundation

///Struct entity for `DefaultError`
@available(*, deprecated, message: "Use NetworkError. Será removido na 5.0.")
public struct DefaultError: Decodable, Sendable {

    ///A `String` message
    var message: String

    ///A optional `String` code
    var code: String?
}
