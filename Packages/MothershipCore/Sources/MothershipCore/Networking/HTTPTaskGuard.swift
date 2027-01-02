import CryptoKit
import Foundation
import Security

/// Retains the first refusal when URLSession reports only a cancellation.
final class HTTPTaskGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let acceptedCertificate: String?
    private let original: ServiceRequest
    private let recheck: @Sendable () throws -> Void
    private let lock = NSLock()
    private var refusal: ServiceError?

    init(acceptedCertificate: String?, original: ServiceRequest, recheck: @escaping @Sendable () throws -> Void) {
        self.acceptedCertificate = acceptedCertificate
        self.original = original
        self.recheck = recheck
    }

    var problem: ServiceError? { lock.withLock { refusal } }

    private func record(_ error: ServiceError) {
        lock.withLock { if refusal == nil { refusal = error } }
    }

    func evaluateTrust(systemTrusts: Bool, fingerprint: String?) -> Bool {
        guard let fingerprint else {
            record(.certificateUntrusted(fingerprint: ""))
            return false
        }
        switch TrustPolicy.decide(systemTrusts: systemTrusts, accepted: acceptedCertificate, actual: fingerprint) {
        case .accept: return true
        case let .untrusted(hash): record(.certificateUntrusted(fingerprint: hash))
        case let .changed(old, new): record(.certificateChanged(old: old, new: new))
        }
        return false
    }

    func redirect(_ request: URLRequest, from: URL?) -> URLRequest? {
        do { return try TrustPolicy.validateRedirect(request, from: from, original: original, recheck: recheck) }
        catch { record(error); return nil }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else { return (.performDefaultHandling, nil) }
        let systemTrusts = SecTrustEvaluateWithError(trust, nil)
        let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        let fingerprint = leaf.map { SHA256.hash(data: SecCertificateCopyData($0) as Data).map { String(format: "%02x", $0) }.joined() }
        if evaluateTrust(systemTrusts: systemTrusts, fingerprint: fingerprint) {
            return (.useCredential, URLCredential(trust: trust))
        }
        return (.cancelAuthenticationChallenge, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        redirect(request, from: response.url)
    }
}
