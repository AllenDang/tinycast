import SwiftUI

struct DynamicToolChoiceField: View {
    let title: String
    let options: [DynamicToolOption]
    @Binding var selection: String
    let menu: Bool
    let labelAbove: Bool

    var body: some View {
        let picker = Picker(title, selection: $selection) {
            ForEach(options) { option in Text(option.label).tag(option.id) }
        }
        if labelAbove {
            DynamicToolFormHeading(title: title) {
                picker.pickerStyle(.menu).labelsHidden().accessibilityLabel(title)
            }
        } else if menu {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.radioGroup)
        }
    }
}

struct DynamicToolStepperField: View {
    let title: String
    let bounds: ClosedRange<Int>
    @Binding var value: Int
    let labelAbove: Bool

    var body: some View {
        let display = value.formatted()
        let stepper = Stepper(value: $value, in: bounds) {
            if labelAbove {
                Text(display).monospacedDigit()
            } else {
                LabeledContent(title, value: display)
            }
        }
        if labelAbove {
            DynamicToolFormHeading(title: title) {
                stepper.fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(title)
                    .accessibilityValue(display)
            }
        } else {
            stepper
        }
    }
}

private struct DynamicToolFormHeading<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title).font(Theme.Typography.sectionHeader).accessibilityHidden(true)
            content
        }
    }
}
