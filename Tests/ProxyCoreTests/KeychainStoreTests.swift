import Foundation
import Testing
@testable import ProxyCore

@Test func savesReplacesAndRemovesAKey() {
    let store = KeychainStore(service: "com.heeric2007.proxy.tests.\(UUID().uuidString)")
    #expect(store.read() == nil)
    #expect(store.save("first"))
    #expect(store.save("second"))
    #expect(store.read() == "second")
    #expect(store.save(""))
    #expect(store.read() == nil)
}
