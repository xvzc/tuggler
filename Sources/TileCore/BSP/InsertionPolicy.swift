public enum InsertionPolicy {
    /// Presel overrides the scheme and its ratio is the new window's share. Without a target the
    /// plan describes the root insertion.
    public static func plan(
        target: WindowID?, targetRect: Rect?, depth: Int, scheme: SplitScheme,
        defaultRatio: Double, presel: Presel?
    ) -> SplitPlan {
        if let presel {
            let ratio = presel.ratio ?? defaultRatio
            switch presel.direction {
            case .west: return SplitPlan(target: presel.target, axis: .horizontal, newIsFirst: true, newRatio: ratio)
            case .east: return SplitPlan(target: presel.target, axis: .horizontal, newIsFirst: false, newRatio: ratio)
            case .north: return SplitPlan(target: presel.target, axis: .vertical, newIsFirst: true, newRatio: ratio)
            case .south: return SplitPlan(target: presel.target, axis: .vertical, newIsFirst: false, newRatio: ratio)
            }
        }
        guard let target else {
            return SplitPlan(target: nil, axis: .horizontal, newIsFirst: false, newRatio: defaultRatio)
        }
        switch scheme {
        case .longestSide:
            let isPortrait = targetRect.map { $0.width < $0.height } ?? false
            return SplitPlan(
                target: target, axis: isPortrait ? .vertical : .horizontal, newIsFirst: false,
                newRatio: defaultRatio)
        case .spiral:
            let step = depth % 4
            return SplitPlan(
                target: target, axis: step % 2 == 0 ? .horizontal : .vertical, newIsFirst: step >= 2,
                newRatio: defaultRatio)
        }
    }
}
