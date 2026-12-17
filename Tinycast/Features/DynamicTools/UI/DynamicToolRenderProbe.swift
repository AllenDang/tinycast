import SwiftUI

struct DynamicToolRenderProbe: Sendable {
    enum Phase: String, Hashable, Sendable { case body, measure, place, decode }
    let record: @Sendable (String, Phase) -> Void
}

private struct DynamicToolRenderProbeKey: EnvironmentKey {
    static let defaultValue: DynamicToolRenderProbe? = nil
}

extension EnvironmentValues {
    var dynamicToolRenderProbe: DynamicToolRenderProbe? {
        get { self[DynamicToolRenderProbeKey.self] }
        set { self[DynamicToolRenderProbeKey.self] = newValue }
    }
}

struct DynamicToolLayoutProbe: Layout {
    let id: String
    let probe: DynamicToolRenderProbe

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        probe.record(id, .measure)
        return subviews.first?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        probe.record(id, .place)
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
}
