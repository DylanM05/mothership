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

    func testAddFailureIsReported() {
        let store = KeychainStore(service: "test", update: { _, _ in errSecItemNotFound },
                                  add: { _ in errSecDuplicateItem }, read: { _ in (errSecItemNotFound, nil) },
                                  remove: { _ in XCTFail("Unexpected delete"); return errSecSuccess })
        XCTAssertThrowsError(try store.save(ServiceCredentials(secret: .apiKey("fixture")), for: UUID())) {
            XCTAssertEqual($0 as? KeychainStoreError, .keychain(errSecDuplicateItem))
        }
    }

    func testLoadAndDeleteStatusesAndInvalidData() throws {
        let credentials = ServiceCredentials(secret: .password(user: "user", password: "fixture"))
        let data = try JSONEncoder().encode(credentials)
        func store(_ status: OSStatus, _ data: Data? = nil) -> KeychainStore {
            KeychainStore(service: "test", update: { _, _ in errSecSuccess }, add: { _ in errSecSuccess },
                          read: { query in
                XCTAssertEqual(query[kSecReturnData as String] as? Bool, true)
                return (status, data)
            }, remove: { _ in status })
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
