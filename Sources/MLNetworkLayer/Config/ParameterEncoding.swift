import Foundation

///Parameter encoding types
@available(*, deprecated, message: "Use APIClient e Request<Response>. Será removido na 5.0.")
public enum ParameterEncoding: Sendable {
    ///Body request with `Json` encoding
    case body

    ///Url request `www-form-urlencoded` with `utf-8` charset
    case url
}
