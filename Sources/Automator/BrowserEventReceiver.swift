import Foundation
import Network

struct BrowserCapturePayload: Codable, Hashable {
    var eventType: String
    var url: String?
    var title: String?
    var tagName: String?
    var selector: String?
    var text: String?
    var valuePreview: String?
    var fieldName: String?
    var timestamp: Double?
}

final class BrowserEventReceiver: @unchecked Sendable {
    private let port: NWEndpoint.Port = 17_777
    private let queue = DispatchQueue(label: "Automatowl.BrowserEventReceiver")
    private var listener: NWListener?
    private let onPayload: @Sendable (BrowserCapturePayload) -> Void

    init(onPayload: @escaping @Sendable (BrowserCapturePayload) -> Void) {
        self.onPayload = onPayload
    }

    func start() {
        guard listener == nil else { return }

        do {
            let listener = try NWListener(using: .tcp, on: port)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            // The app can still record without the browser bridge.
            listener = nil
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { [weak self] data, _, _, _ in
            defer {
                self?.respond(to: connection)
            }
            guard let data, !data.isEmpty else { return }
            guard let payloadData = Self.bodyData(from: data) else { return }
            guard let payload = try? JSONDecoder().decode(BrowserCapturePayload.self, from: payloadData) else { return }
            self?.onPayload(payload)
        }
    }

    private func respond(to connection: NWConnection) {
        let response = """
        HTTP/1.1 204 No Content\r
        Access-Control-Allow-Origin: *\r
        Access-Control-Allow-Methods: POST, OPTIONS\r
        Access-Control-Allow-Headers: Content-Type\r
        Content-Length: 0\r
        Connection: close\r
        \r
        """
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func bodyData(from requestData: Data) -> Data? {
        guard let request = String(data: requestData, encoding: .utf8) else { return nil }
        if request.hasPrefix("OPTIONS ") {
            return nil
        }
        guard let range = request.range(of: "\r\n\r\n") else { return nil }
        return Data(request[range.upperBound...].utf8)
    }
}
