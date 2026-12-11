import SwiftUI

struct TransfersView: View {
    @EnvironmentObject private var transfers: TransferManager

    var body: some View {
        NavigationStack {
            List {
                if transfers.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(tr("Keine Übertragungen"))
                            .font(.headline)
                        Text(tr("Lade Dateien im Tab „PS4-Dateien“ hoch oder starte einen Download im Browser."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowBackground(Color.clear)
                }
                ForEach(transfers.items) { item in
                    TransferRow(item: item)
                        .swipeActions {
                            if item.state.isActive {
                                Button(tr("Abbrechen"), role: .destructive) { transfers.cancel(item) }
                            } else {
                                Button(tr("Entfernen"), role: .destructive) { transfers.remove(item) }
                            }
                        }
                }
            }
            .navigationTitle(tr("Übertragungen"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("Aufräumen")) { transfers.clearFinished() }
                        .disabled(transfers.items.allSatisfy { $0.state.isActive })
                }
            }
        }
    }
}

private struct TransferRow: View {
    @ObservedObject var item: TransferItem
    @EnvironmentObject private var transfers: TransferManager

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: item.isWeb ? "globe" : "iphone")
                    .foregroundStyle(.secondary)
                Text(item.fileName)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                actionButton
            }
            Text("→ \(item.folder)")
                .font(.caption)
                .foregroundStyle(.secondary)

            switch item.state {
            case .waiting:
                Text(tr("Wartet …")).font(.caption).foregroundStyle(.secondary)
            case .running:
                if let fraction = item.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                HStack {
                    Text(progressText)
                    Spacer()
                    Text(Format.speed(item.bytesPerSecond))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            case .finished:
                Label(tr("Fertig – %@", Format.bytes(item.transferredBytes)), systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            case .failed(let message):
                Label(message, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            case .cancelled:
                Label(tr("Abgebrochen"), systemImage: "stop.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
    }

    private var progressText: String {
        if let total = item.totalBytes {
            let percent = Int((item.fraction ?? 0) * 100)
            return "\(Format.bytes(item.transferredBytes)) / \(Format.bytes(total)) (\(percent) %)"
        }
        return Format.bytes(item.transferredBytes)
    }

    @ViewBuilder
    private var actionButton: some View {
        switch item.state {
        case .waiting, .running:
            Button {
                transfers.cancel(item)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        case .failed, .cancelled:
            Button {
                transfers.retry(item)
            } label: {
                Image(systemName: "arrow.clockwise.circle.fill")
            }
            .buttonStyle(.borderless)
        case .finished:
            EmptyView()
        }
    }
}
