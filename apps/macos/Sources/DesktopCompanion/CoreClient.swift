import Foundation

struct CoreResponse: Decodable {
    struct Effect: Decodable {
        let type: String
        let state: String?
        let title: String?
    }

    let id: String?
    let ok: Bool
    let effects: [Effect]
}

final class CoreClient {
    var onEffect: ((CoreResponse.Effect) -> Void)?
    var onError: ((String) -> Void)?

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let readQueue = DispatchQueue(label: "companion.core.read")
    private let completionLock = NSLock()
    private var buffer = Data()
    private var completions: [String: ([String: Any]) -> Void] = [:]
    private(set) var isRunning = false

    func start() {
        guard !isRunning else { return }
        do {
            let root = try RepositoryLocator.root()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "-m", "companion"]
            process.currentDirectoryURL = root.appendingPathComponent("core")
            var environment = ProcessInfo.processInfo.environment
            environment["PYTHONPATH"] = root.appendingPathComponent("core").path
            environment["COMPANION_REPO_ROOT"] = root.path
            process.environment = environment
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.standardError
            process.terminationHandler = { [weak self] process in
                DispatchQueue.main.async {
                    self?.isRunning = false
                    self?.onError?("Companion core exited with status \(process.terminationStatus)")
                }
            }
            output.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                self?.readQueue.async {
                    self?.consume(data)
                }
            }
            try process.run()
            isRunning = true
            send(type: "ping")
        } catch {
            onError?("Unable to start Python core: \(error.localizedDescription)")
        }
    }

    func stop() {
        output.fileHandleForReading.readabilityHandler = nil
        try? input.fileHandleForWriting.close()
        if process.isRunning {
            process.terminate()
        }
        isRunning = false
    }

    func send(
        type: String,
        payload: [String: Any] = [:],
        completion: (([String: Any]) -> Void)? = nil
    ) {
        guard isRunning else { return }
        let requestID = UUID().uuidString
        let message: [String: Any] = [
            "id": requestID,
            "type": type,
            "payload": payload,
        ]
        if let completion {
            completionLock.lock()
            completions[requestID] = completion
            completionLock.unlock()
        }
        guard
            let data = try? JSONSerialization.data(withJSONObject: message),
            var line = String(data: data, encoding: .utf8)?.data(using: .utf8)
        else { return }
        line.append(0x0A)
        do {
            try input.fileHandleForWriting.write(contentsOf: line)
        } catch {
            onError?("Unable to write to Python core: \(error.localizedDescription)")
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.prefix(upTo: newline)
            buffer.removeSubrange(...newline)
            guard !line.isEmpty else { continue }
            do {
                let response = try JSONDecoder().decode(CoreResponse.self, from: line)
                let object = try JSONSerialization.jsonObject(with: line)
                    as? [String: Any]
                DispatchQueue.main.async { [weak self] in
                    for effect in response.effects {
                        self?.onEffect?(effect)
                    }
                    guard
                        let self,
                        let responseID = response.id,
                        let object
                    else { return }
                    self.completionLock.lock()
                    let completion = self.completions.removeValue(forKey: responseID)
                    self.completionLock.unlock()
                    completion?(object)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.onError?("Invalid core response: \(error.localizedDescription)")
                }
            }
        }
    }

}
