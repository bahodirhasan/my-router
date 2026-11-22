import SwiftUI

/// `@State` o'rnini bosadi: Command Line Tools'da SwiftUI makro plagini yo'qligi sababli.
final class StateBox<T>: ObservableObject {
    @Published var value: T
    init(_ v: T) { value = v }
}

@propertyWrapper
struct LocalState<T>: DynamicProperty {
    @StateObject private var box: StateBox<T>

    init(wrappedValue: T) {
        _box = StateObject(wrappedValue: StateBox(wrappedValue))
    }

    var wrappedValue: T {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<T> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }
}
