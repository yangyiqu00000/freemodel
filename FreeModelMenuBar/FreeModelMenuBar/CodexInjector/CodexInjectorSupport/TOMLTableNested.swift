import Foundation

extension TOMLTable {
    /// 在 key path 末端的 table 上设置 key = value。
    /// 自动补齐中间表。递归地修改 self.storage。
    public mutating func setValue(_ value: TOMLValue, at keyPath: String) {
        let parts = keyPath.split(separator: ".").map(String.init)
        if parts.count == 1 {
            self[parts[0]] = value
            return
        }
        recursiveSet(&self.storage, parts: parts, value: value)
    }

    private func recursiveSet(
        _ storage: inout [(String, TOMLValue)],
        parts: [String],
        value: TOMLValue
    ) {
        guard !parts.isEmpty else { return }
        let seg = parts[0]
        let rest = Array(parts.dropFirst())
        if let idx = storage.firstIndex(where: { $0.0 == seg }) {
            if rest.isEmpty {
                storage[idx] = (seg, value)
                return
            }
            if case .table(var sub) = storage[idx].1 {
                recursiveSet(&sub.storage, parts: rest, value: value)
                storage[idx] = (seg, .table(sub))
            } else {
                var newSub = TOMLTable()
                recursiveSet(&newSub.storage, parts: rest, value: value)
                storage[idx] = (seg, .table(newSub))
            }
        } else {
            if rest.isEmpty {
                storage.append((seg, value))
                return
            }
            var newSub = TOMLTable()
            recursiveSet(&newSub.storage, parts: rest, value: value)
            storage.append((seg, .table(newSub)))
        }
    }

    /// 沿 key path 读取值（多段点分路径）
    public func value(at keyPath: String) -> TOMLValue? {
        let parts = keyPath.split(separator: ".").map(String.init)
        var current: TOMLValue? = nil
        for (i, part) in parts.enumerated() {
            if i == 0 {
                current = self[part]
            } else {
                guard case .table(let sub) = current ?? .table(TOMLTable()) else { return nil }
                current = sub[part]
            }
        }
        return current
    }
}
