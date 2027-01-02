import Foundation
import Security
import XCTest
@testable import MothershipCore

final class KeychainStoreTests: XCTestCase {
    func testSaveAddsDeviceOnlyItemWhenMissing() throws {
        let id = UUID()
        let credentials = ServiceCredentials(secret: .apiKey("fixture"))
        let store = KeychainStore(service: "test", update: { query, _ in
            XCTAssertEqual(query[kSecAttrAccount as String] as? String, id.uuidString)
            XCTAssertEqual(query[kSecAttrService as String] as? String, "test")
            return errSecItemNotFound
        }, add: { item in
            XCTAssertEqual(item[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
            XCTAssertNil(item[kSecAttrAccessGroup as String])
            let data = item[kSecValueData as String] as? Data
            XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(ServiceCredentials.self, from: $0) }, credentials)
            return errSecSuccess
        }, read: { _ in (errSecItemNotFound, nil) }, remove: { _ in errSecSuccess })
        try store.save(credentials, for: id)
    }

    func testUpdateDoesNotAddAndErrorsDoNotRemoveExistingItem() throws {
        for status in [errSecSuccess, errSecInteractionNotAllowed] {
            let store = KeychainStore(service: "test", update: { _, changes in
                XCTAssertEqual(changes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
                return status
            }, add: { _ in XCTFail("Unexpected add"); return errSecSuccess },
               read: { _ in (errSecItemNotFound, nil) }, remove: { _ in XCTFail("Unexpected delete"); return errSecSuccess })
            if status == errSecSuccess {
                try store.save(ServiceCredentials(secret: .apiKey("fixture")), for: UUID())
            } else {
                XCTAssertThrowsError(try store.save(ServiceCredentials(secret: .apiKey("fixture")), for: UUID())) {
                    XCTAssertEqual($0 as? KeychainStoreError, .keychain(status))
                }
            }
        }
    }

    func testDuplicateAddRetriesSameScopedUpdateOnce() throws {
        for retryStatus in [errSecSuccess, errSecInteractionNotAllowed, errSecItemNotFound] {
            let id = UUID()
            let credentials = ServiceCredentials(secret: .apiKey("fixture"))
            let calls = UpdateCalls()
            let store = KeychainStore(service: "test", update: { query, changes in
                XCTAssertEqual(query[kSecClass as String] as? String, kSecClassGenericPassword as String)
                XCTAssertEqual(query[kSecAttrService as String] as? String, "test")
                XCTAssertEqual(query[kSecAttrAccount as String] as? String, id.uuidString)
                #if os(macOS)
                XCTAssertEqual(query[kSecUseDataProtectionKeychain as String] as? Bool, true)
                #endif
                XCTAssertEqual(changes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
                let data = changes[kSecValueData as String] as? Data
                XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(ServiceCredentials.self, from: $0) }, credentials)
                return calls.next(first: errSecItemNotFound, later: retryStatus)
            }, add: { item in
                XCTAssertEqual(item[kSecAttrAccount as String] as? String, id.uuidString)
                #if os(macOS)
                XCTAssertEqual(item[kSecUseDataProtectionKeychain as String] as? Bool, true)
                #endif
                return errSecDuplicateItem
            }, read: { _ in (errSecItemNotFound, nil) }, remove: { _ in
                XCTFail("Unexpected delete"); return errSecSuccess
            })
            if retryStatus == errSecSuccess {
                try store.save(credentials, for: id)
            } else {
                XCTAssertThrowsError(try store.save(credentials, for: id)) {
                    XCTAssertEqual($0 as? KeychainStoreError, .keychain(retryStatus))
                }
            }
            XCTAssertEqual(calls.count, 2)
        }
    }

    func testUnrelatedAddFailureIsReportedWithoutRetry() {
        let calls = UpdateCalls()
        let store = KeychainStore(service: "test", update: { _, _ in
            calls.next(first: errSecItemNotFound, later: errSecSuccess)
        }, add: { _ in errSecInteractionNotAllowed }, read: { _ in (errSecItemNotFound, nil) },
           remove: { _ in XCTFail("Unexpected delete"); return errSecSuccess })
        XCTAssertThrowsError(try store.save(ServiceCredentials(secret: .apiKey("fixture")), for: UUID())) {
            XCTAssertEqual($0 as? KeychainStoreError, .keychain(errSecInteractionNotAllowed))
        }
        XCTAssertEqual(calls.count, 1)
    }

    func testLoadAndDeleteStatusesAndInvalidData() throws {
        let credentials = ServiceCredentials(secret: .password(user: "user", password: "fixture"))
        let data = try JSONEncoder().encode(credentials)
        func store(_ status: OSStatus, _ data: Data? = nil) -> KeychainStore {
            KeychainStore(service: "test", update: { _, _ in errSecSuccess }, add: { _ in errSecSuccess },
                          read: { query in
                XCTAssertEqual(query[kSecReturnData as String] as? Bool, true)
                #if os(macOS)
                XCTAssertEqual(query[kSecUseDataProtectionKeychain as String] as? Bool, true)
                #endif
                return (status, data)
            }, remove: { query in
                #if os(macOS)
                XCTAssertEqual(query[kSecUseDataProtectionKeychain as String] as? Bool, true)
                #endif
                return status
            })
        }
        let id = UUID()
        XCTAssertEqual(try store(errSecSuccess, data).load(for: id), credentials)
        XCTAssertNil(try store(errSecItemNotFound).load(for: id))
        XCTAssertNoThrow(try store(errSecItemNotFound).delete(for: id))
        XCTAssertThrowsError(try store(errSecSuccess, Data("fixture".utf8)).load(for: id)) {
            XCTAssertEqual($0 as? KeychainStoreError, .invalidData)
            XCTAssertFalse(String(describing: $0).contains("fixture"))
        }
        XCTAssertThrowsError(try store(errSecInteractionNotAllowed).load(for: id)) {
            XCTAssertEqual($0 as? KeychainStoreError, .keychain(errSecInteractionNotAllowed))
        }
        XCTAssertThrowsError(try store(errSecInteractionNotAllowed).delete(for: id)) {
            XCTAssertEqual($0 as? KeychainStoreError, .keychain(errSecInteractionNotAllowed))
        }
    }
}

private final class UpdateCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int { lock.lock(); defer { lock.unlock() }; return value }

    func next(first: OSStatus, later: OSStatus) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value == 1 ? first : later
    }
}
