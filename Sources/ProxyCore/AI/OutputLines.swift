import Foundation

extension FileHandle {
    /// Lines as another program prints them. `FileHandle.bytes` shares one reader across the whole app, so a quiet
    /// program would hold up every other one.
    var outputLines: AsyncStream<String> {
        AsyncStream { stream in
            nonisolated(unsafe) let handle = self
            Thread.detachNewThread {
                var buffer = Data()
                while case let data = handle.availableData, !data.isEmpty {
                    buffer.append(data)
                    while let end = buffer.firstIndex(of: 0x0A) {
                        stream.yield(String(decoding: buffer[..<end], as: UTF8.self))
                        buffer = Data(buffer[(end + 1)...])
                    }
                }
                if !buffer.isEmpty { stream.yield(String(decoding: buffer, as: UTF8.self)) }
                stream.finish()
            }
        }
    }
}
