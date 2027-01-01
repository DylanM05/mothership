/// One in-memory login per transport.
actor SessionLogin<Value: Sendable & Equatable> {
    private var pending: Task<Value, Error>?
    private var current: Value?

    func value(login: @Sendable @escaping () async throws -> Value) async throws -> Value {
        if let current { return current }
        if let pending { return try await pending.value }

        // Publish the result and clear pending before any waiter can expire it.
        let task = Task {
            defer { pending = nil }
            let value = try await login()
            current = value
            return value
        }
        pending = task
        return try await task.value
    }

    func expire(_ token: Value) {
        if current == token { current = nil }
    }
}
