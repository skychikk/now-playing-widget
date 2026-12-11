import PhotosUI
import SwiftUI
import UIKit

// MARK: - Store

/// Your name and avatar. The original photo is kept so you can crop again.
/// Everything stays on the iPhone.
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    @Published var name: String {
        didSet { UserDefaults.standard.set(name, forKey: Self.nameKey) }
    }
    @Published private(set) var avatar: UIImage? = nil
    @Published private(set) var original: UIImage? = nil

    private static let nameKey = "profile.name"

    private let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("profile", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    private var avatarURL: URL { folder.appendingPathComponent("avatar.jpg") }
    private var originalURL: URL { folder.appendingPathComponent("original.jpg") }

    private init() {
        name = UserDefaults.standard.string(forKey: Self.nameKey) ?? ""
        avatar = (try? Data(contentsOf: avatarURL)).flatMap(UIImage.init(data:))
        original = (try? Data(contentsOf: originalURL)).flatMap(UIImage.init(data:))
    }

    var hasProfile: Bool { avatar != nil || !trimmedName.isEmpty }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// "Влад" or "Ты" when no name is set.
    var displayName: String { trimmedName.isEmpty ? "Ты" : trimmedName }

    func setAvatar(_ cropped: UIImage, original: UIImage) {
        let small = cropped.downscaled(maxSide: 600)
        let big = original.downscaled(maxSide: 2048)
        avatar = small
        self.original = big
        try? small.jpegData(compressionQuality: 0.88)?.write(to: avatarURL, options: .atomic)
        try? big.jpegData(compressionQuality: 0.85)?.write(to: originalURL, options: .atomic)
    }

    func removeAvatar() {
        avatar = nil
        original = nil
        try? FileManager.default.removeItem(at: avatarURL)
        try? FileManager.default.removeItem(at: originalURL)
    }

    /// Avatar as JPEG, for the backup file.
    var avatarJPEG: Data? { avatar?.jpegData(compressionQuality: 0.88) }

    func restore(name: String?, avatarJPEG: Data?) {
        if trimmedName.isEmpty, let name, !name.isEmpty { self.name = name }
        if avatar == nil, let avatarJPEG, let image = UIImage(data: avatarJPEG) {
            setAvatar(image, original: image)
        }
    }
}

// MARK: - Avatar

struct AvatarView: View {
    let image: UIImage?
    let name: String
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0xA78BFA), Color(hex: 0xF472B6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let letter = name.trimmingCharacters(in: .whitespaces).first {
                        Text(String(letter).uppercased())
                            .font(.system(size: size * 0.44, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: max(1, size / 40)))
    }
}

/// Avatar and greeting at the top of the app; opens the profile editor.
struct ProfileHeaderButton: View {
    @ObservedObject private var profile = ProfileStore.shared
    @ObservedObject private var cloud = CloudAccount.shared
    @State private var showEditor = false

    var body: some View {
        Button {
            showEditor = true
        } label: {
            HStack(spacing: 12) {
                AvatarView(image: profile.avatar, name: profile.name, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.hasProfile ? "Привет, \(profile.displayName)!" : "Добавь свой профиль")
                        .font(.headline)
                    Text(cloud.session?.email.map { "☁️ \($0)" } ?? (profile.hasProfile ? "Изменить профиль" : "Фото, имя и вход в облако"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showEditor) { ProfileSheet() }
    }
}

// MARK: - Editor

struct ProfileSheet: View {
    @ObservedObject private var profile = ProfileStore.shared
    @EnvironmentObject private var spotify: SpotifyConnection
    @Environment(\.dismiss) private var dismiss

    @State private var pickedItem: PhotosPickerItem?
    @State private var cropping: CropRequest?
    @State private var isLoading = false
    @State private var errorText: String?

    struct CropRequest: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    ZStack(alignment: .bottomTrailing) {
                        AvatarView(image: profile.avatar, name: profile.name, size: 150)
                            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
                        PhotosPicker(selection: $pickedItem, matching: .images) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 46, height: 46)
                                .background(Circle().fill(.white))
                        }
                        .accessibilityLabel("Выбрать фото")
                    }
                    .padding(.top, 12)
                    .overlay { if isLoading { ProgressView().tint(.white) } }

                    CloudAccountCard()

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Имя").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                        TextField("Как тебя называть", text: $profile.name)
                            .textInputAutocapitalization(.words)
                            .font(.title3.weight(.semibold))
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)))
                    }

                    VStack(spacing: 10) {
                        PhotosPicker(selection: $pickedItem, matching: .images) {
                            rowLabel("Выбрать фото из галереи", "photo.on.rectangle")
                        }
                        if let original = profile.original {
                            Button { cropping = CropRequest(image: original) } label: {
                                rowLabel("Обрезать заново", "crop.rotate")
                            }
                        }
                        if spotify.isConnected {
                            Button { Task { await useSpotifyPhoto() } } label: {
                                rowLabel("Взять фото и имя из Spotify", "person.crop.circle.badge.checkmark")
                            }
                        }
                        if profile.avatar != nil {
                            Button(role: .destructive) { profile.removeAvatar() } label: {
                                rowLabel("Удалить фото", "trash", tint: .red)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if let errorText {
                        Text(errorText).font(.footnote).foregroundStyle(.orange)
                    }

                    Text("Фото и имя видны только тебе: в приложении, в «Мой Wrapped» и на картинках, которыми ты делишься.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
            .background(AppBackground())
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() }.fontWeight(.bold) }
            }
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task { await load(item) }
            }
            .fullScreenCover(item: $cropping) { request in
                AvatarCropper(image: request.image) { cropped in
                    profile.setAvatar(cropped, original: request.image)
                    cropping = nil
                } onCancel: {
                    cropping = nil
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private func rowLabel(_ title: String, _ symbol: String, tint: Color = .white) -> some View {
        Label(title, systemImage: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)))
    }

    private func load(_ item: PhotosPickerItem) async {
        isLoading = true
        defer {
            isLoading = false
            pickedItem = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            errorText = "Не получилось открыть это фото."
            return
        }
        errorText = nil
        cropping = CropRequest(image: image.downscaled(maxSide: 2048))
    }

    private func useSpotifyPhoto() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let me = try await SpotifyAPI.currentUserProfile()
            if profile.trimmedName.isEmpty, let name = me.name { profile.name = name }
            guard let link = me.imageURL, let url = URL(string: link) else {
                errorText = "В твоём профиле Spotify нет фото."
                return
            }
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let image = UIImage(data: data) else { throw SpotifyError.badResponse }
            errorText = nil
            cropping = CropRequest(image: image)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Cropping

/// Move with one finger, zoom and rotate with two, or turn by 90°.
/// The part inside the circle becomes the avatar.
struct AvatarCropper: View {
    let image: UIImage
    let onDone: (UIImage) -> Void
    let onCancel: () -> Void

    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var rotation: Angle = .zero
    @State private var baseRotation: Angle = .zero

    private let cropSize: CGFloat = 300

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            photo
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            offset = CGSize(width: baseOffset.width + value.translation.width,
                                            height: baseOffset.height + value.translation.height)
                        }
                        .onEnded { _ in baseOffset = offset }
                        .simultaneously(with:
                            MagnifyGesture()
                                .onChanged { value in scale = min(8, max(1, baseScale * value.magnification)) }
                                .onEnded { _ in baseScale = scale }
                        )
                        .simultaneously(with:
                            RotateGesture()
                                .onChanged { value in rotation = baseRotation + value.rotation }
                                .onEnded { _ in baseRotation = rotation }
                        )
                )

            // Dim everything outside the circle
            Rectangle()
                .fill(.black.opacity(0.6))
                .mask {
                    ZStack {
                        Rectangle()
                        Circle().frame(width: cropSize, height: cropSize).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
                .allowsHitTesting(false)
                .ignoresSafeArea()
            Circle()
                .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                .frame(width: cropSize, height: cropSize)
                .allowsHitTesting(false)

            VStack {
                Text("Двигай и приближай фото")
                    .font(.headline)
                    .padding(.top, 20)
                Text("Одним пальцем — сдвинуть, двумя — приблизить и повернуть")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                HStack(spacing: 14) {
                    toolButton("rotate.left", "Повернуть") {
                        withAnimation(.spring(duration: 0.35)) {
                            rotation -= .degrees(90)
                            baseRotation = rotation
                        }
                    }
                    toolButton("arrow.counterclockwise", "Сбросить") {
                        withAnimation(.spring(duration: 0.35)) {
                            scale = 1; baseScale = 1
                            offset = .zero; baseOffset = .zero
                            rotation = .zero; baseRotation = .zero
                        }
                    }
                }
                HStack(spacing: 12) {
                    Button("Отмена", action: onCancel)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(.white.opacity(0.14)))
                    Button("Готово") { onDone(render()) }
                        .font(.body.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(.white))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .statusBarHidden()
    }

    /// The photo as placed by the gestures, in a crop-sized square.
    private var photo: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: cropSize, height: cropSize)
            .scaleEffect(scale)
            .rotationEffect(rotation)
            .offset(offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    private func toolButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 10)
    }

    /// Renders exactly what's inside the circle as a square image.
    private func render() -> UIImage {
        let content = Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: cropSize, height: cropSize)
            .scaleEffect(scale)
            .rotationEffect(rotation)
            .offset(offset)
            .frame(width: cropSize, height: cropSize)
            .clipped()
        let renderer = ImageRenderer(content: content)
        renderer.scale = 600 / cropSize
        return renderer.uiImage ?? image
    }
}
