import SwiftUI

/// A filter that opens its choices, as a button in the bar or as a row of the panel.
struct TitleMenu<Value: Hashable>: View {
    let name: String
    let value: String
    let row: Bool
    let options: [(String, Value)]
    let now: Value
    let pick: (Value) -> Void

    var body: some View {
        if row { menu.buttonStyle(RowStyle()) } else { menu.buttonStyle(PillStyle()) }
    }

    private var menu: some View {
        Menu {
            ForEach(options.indices, id: \.self) { i in
                Button { pick(options[i].1) } label: {
                    if options[i].1 == now { Label(options[i].0, systemImage: "checkmark") } else { Text(options[i].0) }
                }
            }
        } label: {
            HStack(spacing: 14) {
                Text(name).font(.system(size: 27, weight: .semibold)).opacity(row ? 1 : 0.65)
                if row { Spacer(minLength: 0) }
                Text(value.count > 26 ? "\(value.prefix(25))…" : value).font(.system(size: row ? 25 : 27, weight: .semibold)).opacity(row ? 0.72 : 1).lineLimit(1)
                if !row { Image(systemName: "chevron.down").font(.system(size: 20, weight: .bold)) }
            }
        }
        .menuStyle(.button)
        .accessibilityLabel("\(name): \(value)")
    }
}

struct TitleSwitch: View {
    let name: String
    let on: Bool
    let row: Bool
    let action: () -> Void

    var body: some View {
        if row { button.buttonStyle(RowStyle()) } else { button.buttonStyle(PillStyle(primary: on)) }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(name).font(.system(size: 27, weight: .semibold))
                if row { Spacer(minLength: 0); Text(on ? "On" : "Off").font(.system(size: 25, weight: .semibold)).opacity(0.72) }
                if !row, on { Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)) }
            }
        }
        .accessibilityLabel("\(name), \(on ? "on" : "off")")
    }
}
