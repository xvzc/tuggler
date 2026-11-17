/// Draws the focused window's border; nil hides it. Called after every state change, also when the target is
/// unchanged, so the presenter can keep the border ordered directly above its window.
@MainActor public protocol BorderPresenting: AnyObject { func showBorder(_ target: BorderTarget?) }
