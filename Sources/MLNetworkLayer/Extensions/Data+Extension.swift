import Foundation

extension Data {
    /// Os mesmos bytes, ou `{}` quando vazio, para a API antiga decodificar respostas sem corpo.
    var value: Data {
        isEmpty ? Data("{}".utf8) : self
    }

    /// Texto UTF-8 para o log de debug, com `\/` do JSON mostrado como `/`.
    func toString() -> String? {
        String(data: self, encoding: .utf8)?.replacingOccurrences(of: "\\/", with: "/")
    }
}
