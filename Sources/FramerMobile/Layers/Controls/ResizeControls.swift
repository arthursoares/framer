import SwiftUI
import FramerCore

// MARK: - Resize Controls

struct ResizeControls: View {
    var params: ResizeLayerParams
    var onChange: (ResizeLayerParams) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            DimensionField(label: "Max Width", value: params.maxWidth, pairedValue: params.maxHeight) {
                var p = params; p.maxWidth = $0; onChange(p)
            }
            DimensionField(label: "Max Height", value: params.maxHeight, pairedValue: params.maxWidth) {
                var p = params; p.maxHeight = $0; onChange(p)
            }
        }
    }
}

