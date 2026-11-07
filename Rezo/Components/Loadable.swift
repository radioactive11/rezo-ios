// A part of a page that loads on its own: still loading, there, or failed.
enum Loadable<Value> {
    case loading
    case loaded(Value)
    case failed

    var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }
}
