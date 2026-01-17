import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Media Picker View

struct MediaPickerView: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    @Binding var selectedVideoURL: URL?
    var allowsVideo: Bool = true
    var onDismiss: (() -> Void)?

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = 1

        if allowsVideo {
            configuration.filter = .any(of: [.images, .videos])
        } else {
            configuration.filter = .images
        }

        configuration.preferredAssetRepresentationMode = .current

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: MediaPickerView

        init(_ parent: MediaPickerView) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true) {
                self.parent.onDismiss?()
            }

            guard let result = results.first else { return }
            let itemProvider = result.itemProvider

            // Check for video first
            if itemProvider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                itemProvider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, error in
                    if let error = error {
                        print("Error loading video: \(error)")
                        return
                    }

                    guard let url = url else { return }

                    // Copy to temp directory since the provided URL is temporary
                    let tempURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString)
                        .appendingPathExtension(url.pathExtension)

                    do {
                        try FileManager.default.copyItem(at: url, to: tempURL)
                        DispatchQueue.main.async {
                            self.parent.selectedVideoURL = tempURL
                            self.parent.selectedImage = nil
                        }
                    } catch {
                        print("Error copying video: \(error)")
                    }
                }
            }
            // Check for image
            else if itemProvider.canLoadObject(ofClass: UIImage.self) {
                itemProvider.loadObject(ofClass: UIImage.self) { image, error in
                    if let error = error {
                        print("Error loading image: \(error)")
                        return
                    }

                    DispatchQueue.main.async {
                        self.parent.selectedImage = image as? UIImage
                        self.parent.selectedVideoURL = nil
                    }
                }
            }
        }
    }
}

// MARK: - Camera Picker View

struct CameraPickerView: UIViewControllerRepresentable {
    @Binding var capturedImage: UIImage?
    @Binding var capturedVideoURL: URL?
    var mediaType: UIImagePickerController.CameraCaptureMode = .photo
    var onDismiss: (() -> Void)?

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator

        if mediaType == .video {
            picker.mediaTypes = [UTType.movie.identifier]
            picker.cameraCaptureMode = .video
            picker.videoQuality = .typeMedium
        } else {
            picker.mediaTypes = [UTType.image.identifier]
            picker.cameraCaptureMode = .photo
        }

        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPickerView

        init(_ parent: CameraPickerView) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true) {
                self.parent.onDismiss?()
            }

            if let image = info[.originalImage] as? UIImage {
                parent.capturedImage = image
                parent.capturedVideoURL = nil
            } else if let videoURL = info[.mediaURL] as? URL {
                // Copy to temp directory
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(videoURL.pathExtension)

                do {
                    try FileManager.default.copyItem(at: videoURL, to: tempURL)
                    parent.capturedVideoURL = tempURL
                    parent.capturedImage = nil
                } catch {
                    print("Error copying video: \(error)")
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true) {
                self.parent.onDismiss?()
            }
        }
    }
}

// MARK: - Media Selection Sheet

struct MediaSelectionSheet: View {
    @Binding var isPresented: Bool
    @Binding var selectedImage: UIImage?
    @Binding var selectedVideoURL: URL?
    var allowsVideo: Bool = true

    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var showVideoCamera = false

    var body: some View {
        VStack(spacing: 20) {
            Text("メディアを選択")
                .font(.headline)
                .foregroundColor(.white)

            HStack(spacing: 30) {
                // Photo Library
                Button {
                    showPhotoPicker = true
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 32))
                        Text("ライブラリ")
                            .font(.caption)
                    }
                    .foregroundColor(.white)
                    .frame(width: 80, height: 80)
                    .background(Color.blue.opacity(0.3))
                    .cornerRadius(12)
                }

                // Camera (Photo)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "camera")
                                .font(.system(size: 32))
                            Text("写真撮影")
                                .font(.caption)
                        }
                        .foregroundColor(.white)
                        .frame(width: 80, height: 80)
                        .background(Color.green.opacity(0.3))
                        .cornerRadius(12)
                    }
                }

                // Camera (Video)
                if allowsVideo && UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showVideoCamera = true
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "video")
                                .font(.system(size: 32))
                            Text("動画撮影")
                                .font(.caption)
                        }
                        .foregroundColor(.white)
                        .frame(width: 80, height: 80)
                        .background(Color.orange.opacity(0.3))
                        .cornerRadius(12)
                    }
                }
            }

            Button("キャンセル") {
                isPresented = false
            }
            .foregroundColor(.white.opacity(0.7))
        }
        .padding(30)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.black.opacity(0.8))
        )
        .sheet(isPresented: $showPhotoPicker) {
            MediaPickerView(
                selectedImage: $selectedImage,
                selectedVideoURL: $selectedVideoURL,
                allowsVideo: allowsVideo,
                onDismiss: { isPresented = false }
            )
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPickerView(
                capturedImage: $selectedImage,
                capturedVideoURL: $selectedVideoURL,
                mediaType: .photo,
                onDismiss: { isPresented = false }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showVideoCamera) {
            CameraPickerView(
                capturedImage: $selectedImage,
                capturedVideoURL: $selectedVideoURL,
                mediaType: .video,
                onDismiss: { isPresented = false }
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - Media Preview View

struct MediaPreviewView: View {
    let image: UIImage?
    let videoURL: URL?
    var onRemove: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 80, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if let videoURL = videoURL {
                VideoThumbnailView(url: videoURL)
                    .frame(width: 80, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(.white)
                            .shadow(radius: 2)
                    )
            }

            // Remove button
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .background(Circle().fill(Color.black.opacity(0.5)))
            }
            .offset(x: 8, y: -8)
        }
    }
}

// MARK: - Video Thumbnail View

struct VideoThumbnailView: View {
    let url: URL
    @State private var thumbnail: UIImage?

    var body: some View {
        Group {
            if let thumbnail = thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .overlay(
                        ProgressView()
                            .tint(.white)
                    )
            }
        }
        .onAppear {
            generateThumbnail()
        }
    }

    private func generateThumbnail() {
        Task {
            let image = await MediaManager.shared.generateThumbnail(from: url)
            await MainActor.run {
                self.thumbnail = image
            }
        }
    }
}

// MARK: - Media Attachment Button

struct MediaAttachmentButton: View {
    @Binding var showMediaPicker: Bool
    var hasAttachment: Bool

    var body: some View {
        Button {
            showMediaPicker = true
        } label: {
            Image(systemName: hasAttachment ? "photo.fill" : "photo")
                .font(.system(size: 20))
                .foregroundColor(hasAttachment ? .cyan : .white.opacity(0.7))
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(hasAttachment ? Color.cyan.opacity(0.2) : Color.white.opacity(0.1))
                )
        }
    }
}
