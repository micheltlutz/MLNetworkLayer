import Foundation

///NetworkErrors protocol
@available(*, deprecated, message: "Use NetworkError. Será removido na 5.0.")
public protocol NetworkErrorsProtocol: Sendable {
    ///The `Int` code
    var code: Int { get }

    ///The humam like optional `String` `errorDescription`
    var errorDescription: String? { get }
}
