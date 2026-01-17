import Foundation
import MultipeerConnectivity
import Combine

// MARK: - Media Transfer Manager

/// Wi-Fi大容量メディア転送を管理するクラス
@MainActor
class MediaTransferManager: ObservableObject {
    static let shared = MediaTransferManager()

    // MARK: - Published Properties

    @Published var activeTransfers: [UUID: TransferState] = [:]
    @Published var pendingRequests: [MediaRequest] = []

    // MARK: - Transfer State

    struct TransferState: Identifiable {
        let id: UUID
        let mediaID: UUID
        let mediaType: MediaType
        let direction: TransferDirection
        let peerName: String
        var progress: Double
        var bytesTransferred: Int64
        var totalBytes: Int64
        var status: TransferStatus
        var error: String?
        let startTime: Date

        enum TransferDirection {
            case upload
            case download
        }

        enum TransferStatus {
            case waiting
            case inProgress
            case completed
            case failed
            case cancelled
        }

        var formattedProgress: String {
            String(format: "%.0f%%", progress * 100)
        }

        var formattedSpeed: String {
            let elapsed = Date().timeIntervalSince(startTime)
            guard elapsed > 0 else { return "-- KB/s" }
            let bytesPerSecond = Double(bytesTransferred) / elapsed
            let formatter = ByteCountFormatter()
            formatter.countStyle = .binary
            return "\(formatter.string(fromByteCount: Int64(bytesPerSecond)))/s"
        }
    }

    // MARK: - Configuration

    private let maxConcurrentTransfers = 3
    private let chunkSize = 512 * 1024 // 512KB chunks for progress tracking
    private var progressObservers: [UUID: NSKeyValueObservation] = [:]

    // MARK: - Initialization

    private init() {
        setupNotificationObservers()
    }

    private func setupNotificationObservers() {
        NotificationCenter.default.addObserver(
            forName: .mediaTransferProgress,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                self?.handleProgressNotification(notification)
            }
        }

        NotificationCenter.default.addObserver(
            forName: .mediaTransferComplete,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                self?.handleCompletionNotification(notification)
            }
        }
    }

    // MARK: - Transfer Initiation

    /// Start sending media to peers
    func startUpload(
        mediaID: UUID,
        mediaType: MediaType,
        url: URL,
        to peers: [MCPeerID],
        using session: MCSession
    ) {
        for peer in peers {
            let transferID = UUID()
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0

            let state = TransferState(
                id: transferID,
                mediaID: mediaID,
                mediaType: mediaType,
                direction: .upload,
                peerName: peer.displayName,
                progress: 0,
                bytesTransferred: 0,
                totalBytes: fileSize,
                status: .waiting,
                startTime: Date()
            )
            activeTransfers[transferID] = state

            // Start the transfer
            Task {
                await performUpload(
                    transferID: transferID,
                    url: url,
                    mediaID: mediaID,
                    mediaType: mediaType,
                    to: peer,
                    using: session
                )
            }
        }
    }

    private func performUpload(
        transferID: UUID,
        url: URL,
        mediaID: UUID,
        mediaType: MediaType,
        to peer: MCPeerID,
        using session: MCSession
    ) async {
        guard var state = activeTransfers[transferID] else { return }
        state.status = .inProgress
        activeTransfers[transferID] = state

        let resourceName = "\(mediaID.uuidString)_\(mediaType.rawValue).\(url.pathExtension)"

        // Use sendResource for large file transfer
        let progress = session.sendResource(
            at: url,
            withName: resourceName,
            toPeer: peer
        ) { error in
            Task { @MainActor in
                if let error = error {
                    self.handleTransferError(transferID: transferID, error: error)
                } else {
                    self.handleTransferComplete(transferID: transferID)
                }
            }
        }

        // Observe progress
        if let progress = progress {
            let observation = progress.observe(\.fractionCompleted) { [weak self] prog, _ in
                Task { @MainActor in
                    self?.updateProgress(transferID: transferID, fraction: prog.fractionCompleted, bytes: prog.completedUnitCount)
                }
            }
            progressObservers[transferID] = observation
        }
    }

    /// Start downloading media from a peer
    func startDownload(
        mediaID: UUID,
        mediaType: MediaType,
        fromPeer peerName: String,
        resourceName: String,
        progress: Progress
    ) {
        let transferID = UUID()

        let state = TransferState(
            id: transferID,
            mediaID: mediaID,
            mediaType: mediaType,
            direction: .download,
            peerName: peerName,
            progress: 0,
            bytesTransferred: 0,
            totalBytes: progress.totalUnitCount,
            status: .inProgress,
            startTime: Date()
        )
        activeTransfers[transferID] = state

        // Observe progress
        let observation = progress.observe(\.fractionCompleted) { [weak self] prog, _ in
            Task { @MainActor in
                self?.updateProgress(transferID: transferID, fraction: prog.fractionCompleted, bytes: prog.completedUnitCount)
            }
        }
        progressObservers[transferID] = observation
    }

    // MARK: - Progress Handling

    private func updateProgress(transferID: UUID, fraction: Double, bytes: Int64) {
        guard var state = activeTransfers[transferID] else { return }
        state.progress = fraction
        state.bytesTransferred = bytes
        activeTransfers[transferID] = state
    }

    private func handleTransferComplete(transferID: UUID) {
        guard var state = activeTransfers[transferID] else { return }
        state.status = .completed
        state.progress = 1.0
        activeTransfers[transferID] = state

        // Clean up observer
        progressObservers.removeValue(forKey: transferID)

        // Remove from active after delay
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000) // 3 seconds
            await MainActor.run {
                self.activeTransfers.removeValue(forKey: transferID)
            }
        }

        // Notify completion
        NotificationCenter.default.post(
            name: .mediaTransferComplete,
            object: nil,
            userInfo: ["mediaID": state.mediaID, "success": true]
        )
    }

    private func handleTransferError(transferID: UUID, error: Error) {
        guard var state = activeTransfers[transferID] else { return }
        state.status = .failed
        state.error = error.localizedDescription
        activeTransfers[transferID] = state

        // Clean up observer
        progressObservers.removeValue(forKey: transferID)

        print("⚠️ Transfer failed: \(error.localizedDescription)")
    }

    // MARK: - Notification Handlers

    private func handleProgressNotification(_ notification: Notification) {
        guard let resourceName = notification.userInfo?["resourceName"] as? String,
              let progress = notification.userInfo?["progress"] as? Progress else { return }

        // Parse mediaID from resourceName
        let components = resourceName.split(separator: "_")
        guard let mediaIDString = components.first,
              let mediaID = UUID(uuidString: String(mediaIDString)) else { return }

        // Find or create transfer state
        if let existingTransfer = activeTransfers.values.first(where: { $0.mediaID == mediaID && $0.direction == .download }) {
            updateProgress(
                transferID: existingTransfer.id,
                fraction: progress.fractionCompleted,
                bytes: progress.completedUnitCount
            )
        }
    }

    private func handleCompletionNotification(_ notification: Notification) {
        guard let resourceName = notification.userInfo?["resourceName"] as? String,
              let localURL = notification.userInfo?["localURL"] as? URL else { return }

        // Parse mediaID and type from resourceName
        let components = resourceName.split(separator: "_")
        guard let mediaIDString = components.first,
              let mediaID = UUID(uuidString: String(mediaIDString)) else { return }

        // Find transfer and mark complete
        if let transfer = activeTransfers.values.first(where: { $0.mediaID == mediaID && $0.direction == .download }) {
            // Save to storage
            Task {
                await saveReceivedMedia(mediaID: mediaID, from: localURL)
                await MainActor.run {
                    self.handleTransferComplete(transferID: transfer.id)
                }
            }
        }
    }

    // MARK: - Media Storage

    private func saveReceivedMedia(mediaID: UUID, from localURL: URL) async {
        do {
            let data = try Data(contentsOf: localURL)
            let fileExtension = localURL.pathExtension

            // Save to permanent storage
            _ = StorageManager.shared.saveMediaFile(data, mediaID: mediaID, fileExtension: fileExtension)

            // Also cache for quick access
            _ = MediaManager.shared.saveToCache(data, mediaID: mediaID)

            print("✅ メディア保存完了: \(mediaID)")
        } catch {
            print("⚠️ メディア保存失敗: \(error)")
        }
    }

    // MARK: - Cancel Transfer

    func cancelTransfer(_ transferID: UUID) {
        guard var state = activeTransfers[transferID] else { return }
        state.status = .cancelled
        activeTransfers[transferID] = state

        // Clean up observer
        progressObservers.removeValue(forKey: transferID)

        // Remove after short delay
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            await MainActor.run {
                self.activeTransfers.removeValue(forKey: transferID)
            }
        }
    }

    // MARK: - Request Queue

    func queueRequest(_ request: MediaRequest) {
        pendingRequests.append(request)
    }

    func processNextRequest(using session: MCSession) {
        guard !pendingRequests.isEmpty else { return }
        let request = pendingRequests.removeFirst()

        // Find peer and send request
        // This would typically be handled by MultipeerManager
        print("📨 Processing media request: \(request.mediaID)")
    }

    // MARK: - Utility

    var hasActiveTransfers: Bool {
        !activeTransfers.values.filter { $0.status == .inProgress }.isEmpty
    }

    var activeUploadCount: Int {
        activeTransfers.values.filter { $0.direction == .upload && $0.status == .inProgress }.count
    }

    var activeDownloadCount: Int {
        activeTransfers.values.filter { $0.direction == .download && $0.status == .inProgress }.count
    }

    func clearCompletedTransfers() {
        activeTransfers = activeTransfers.filter { $0.value.status == .inProgress || $0.value.status == .waiting }
    }
}

// MARK: - Transfer Progress View

import SwiftUI

struct TransferProgressView: View {
    @ObservedObject var transferManager = MediaTransferManager.shared

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(transferManager.activeTransfers.values)) { transfer in
                TransferItemView(transfer: transfer)
            }
        }
        .padding()
    }
}

struct TransferItemView: View {
    let transfer: MediaTransferManager.TransferState

    var body: some View {
        HStack(spacing: 12) {
            // Icon
            Image(systemName: transfer.direction == .upload ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                .font(.title2)
                .foregroundColor(iconColor)

            VStack(alignment: .leading, spacing: 4) {
                // Peer name and type
                HStack {
                    Text(transfer.peerName)
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Spacer()
                    Text(transfer.formattedProgress)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // Progress bar
                ProgressView(value: transfer.progress)
                    .tint(progressColor)

                // Speed and status
                HStack {
                    Text(transfer.formattedSpeed)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    statusLabel
                }
            }
        }
        .padding(12)
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }

    private var iconColor: Color {
        switch transfer.status {
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        default: return .blue
        }
    }

    private var progressColor: Color {
        switch transfer.status {
        case .completed: return .green
        case .failed: return .red
        default: return .cyan
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch transfer.status {
        case .waiting:
            Text("待機中")
                .font(.caption2)
                .foregroundColor(.orange)
        case .inProgress:
            Text(transfer.direction == .upload ? "送信中" : "受信中")
                .font(.caption2)
                .foregroundColor(.blue)
        case .completed:
            Text("完了")
                .font(.caption2)
                .foregroundColor(.green)
        case .failed:
            Text("失敗")
                .font(.caption2)
                .foregroundColor(.red)
        case .cancelled:
            Text("キャンセル")
                .font(.caption2)
                .foregroundColor(.orange)
        }
    }
}
