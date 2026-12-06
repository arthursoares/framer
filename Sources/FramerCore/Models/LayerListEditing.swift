import Foundation

extension CompositionLayer {
    /// A copy of this layer with a fresh identity and every other parameter
    /// preserved, including `enabled`.
    ///
    /// Implemented as a Codable round-trip with a re-minted `params.id`, so it
    /// covers every layer case (and any added later) without a per-case
    /// switch. Returns nil only if the layer cannot round-trip, which no
    /// shipped layer does (covered by `LayerListEditingTests`).
    public func duplicated() -> CompositionLayer? {
        do {
            let data = try JSONEncoder().encode(self)
            guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  var params = object["params"] as? [String: Any] else { return nil }
            params["id"] = UUID().uuidString
            object["params"] = params
            let copyData = try JSONSerialization.data(withJSONObject: object)
            return try JSONDecoder().decode(CompositionLayer.self, from: copyData)
        } catch {
            return nil
        }
    }
}

extension Array where Element == CompositionLayer {
    /// Inserts a copy of the layer `id` directly below it (render order is top
    /// to bottom, so the copy applies right after the original).
    /// - Returns: the copy's id, or nil if `id` isn't in the list.
    @discardableResult
    public mutating func duplicateLayer(id: UUID) -> UUID? {
        guard let index = firstIndex(where: { $0.id == id }),
              let copy = self[index].duplicated() else { return nil }
        insert(copy, at: index + 1)
        return copy.id
    }
}
