import SwiftUI
import UIKit

struct ColorPalettePicker: View {
    let colors: [String]
    let customColorTitle: String
    @Binding var selection: String

    private let columns = Array(repeating: GridItem(.flexible()), count: 6)

    private var customColor: Binding<Color> {
        Binding {
            Color(hex: selection)
        } set: { newValue in
            selection = newValue.hexString
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(colors, id: \.self) { color in
                    Button {
                        selection = color
                    } label: {
                        colorSwatch(color)
                    }
                    .buttonStyle(.plain)
                }
            }

            ColorPicker(customColorTitle, selection: customColor, supportsOpacity: false)
                .font(.subheadline)
        }
        .padding(.vertical, 4)
    }

    private func colorSwatch(_ hex: String) -> some View {
        let color = Color(hex: hex)

        return Circle()
            .fill(color)
            .frame(width: 34, height: 34)
            .overlay {
                if selection.caseInsensitiveCompare(hex) == .orderedSame {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                }
            }
            .overlay {
                Circle()
                    .stroke(.white.opacity(0.75), lineWidth: 1)
                    .padding(1)
            }
            .shadow(color: color.opacity(0.18), radius: 4, x: 0, y: 2)
    }
}

extension Color {
    var hexString: String {
        let uiColor = UIColor(self)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return "#2F80ED"
        }

        let redValue = Int((red * 255).rounded())
        let greenValue = Int((green * 255).rounded())
        let blueValue = Int((blue * 255).rounded())
        return String(format: "#%02X%02X%02X", redValue, greenValue, blueValue)
    }
}
