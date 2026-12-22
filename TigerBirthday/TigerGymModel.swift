import AVFoundation
import Combine
import SwiftUI

@MainActor
final class TigerGymModel: ObservableObject {
    enum Screen {
        case home, instruction, review, reward
    }

    enum Review {
        case checking, saving, accepted, rejected, checkFailed, saveFailed
    }

    enum Reward {
        case idle, rendering, ready(URL), failed
    }

    enum CameraProblem: String, Identifiable {
        case unavailable, denied, captureFailed

        var id: String { rawValue }
    }

    @Published private(set) var screen: Screen = .home
    @Published private(set) var count: Int?
    @Published private(set) var loadFailed = false
    @Published private(set) var greetingDay: String?
    @Published private(set) var review: Review = .checking
    @Published private(set) var reward: Reward = .idle
    @Published private(set) var preview: UIImage?
    @Published private(set) var requestingCamera = false
    @Published var cameraPresented = false
    @Published var cameraProblem: CameraProblem?

    private let store = WorkoutStore()
    private let verifier = GymPhotoVerifier()
    private var photo: Data?
    private var attemptID: UUID?
    private var rejectedPhotoTaps = 0
    private var loading = false

    func load() async {
        guard count == nil, !loading else { return }
        loading = true
        loadFailed = false
        defer { loading = false }
        do {
            let savedCount = try await store.count()
            count = savedCount
            if savedCount == WorkoutProgress.goal {
                buildReward()
            }
        } catch {
            loadFailed = true
        }
    }

    func updateGreeting() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let now = Date()
        let today = BirthdayGreeting.dayID(date: now, calendar: calendar)

        if greetingDay != today {
            greetingDay = BirthdayGreeting.claim(date: now, calendar: calendar, defaults: .standard)
        }
    }

    func dismissGreeting() {
        greetingDay = nil
    }

    func goHome() {
        screen = .home
        preview = nil
        photo = nil
        attemptID = nil
    }

    func startWorkout() {
        guard let count, count < WorkoutProgress.goal else { return }
        screen = .instruction
    }

    func openCamera() async {
        guard !requestingCamera, !cameraPresented else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            cameraProblem = .unavailable
            return
        }

        requestingCamera = true
        defer { requestingCamera = false }
        let authorized: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorized = true
        case .notDetermined:
            authorized = await AVCaptureDevice.requestAccess(for: .video)
        default:
            authorized = false
        }

        if authorized {
            cameraPresented = true
        } else {
            cameraProblem = .denied
        }
    }

    func captured(_ data: Data?) {
        cameraPresented = false
        guard let data, let image = UIImage(data: data) else {
            cameraProblem = .captureFailed
            return
        }

        photo = data
        preview = image
        attemptID = UUID()
        rejectedPhotoTaps = 0
        review = .checking
        screen = .review
        Task { await checkPhoto() }
    }

    func retryCheck() {
        guard review == .checkFailed else { return }
        review = .checking
        Task { await checkPhoto() }
    }

    func tapRejectedPhoto() {
        guard screen == .review, review == .rejected, !requestingCamera, !cameraPresented else { return }
        rejectedPhotoTaps += 1
        guard rejectedPhotoTaps == 5 else { return }

        review = .saving
        Task { await savePhoto() }
    }

    func retrySave() {
        guard review == .saveFailed else { return }
        review = .saving
        Task { await savePhoto() }
    }

    func showReward() {
        screen = .reward
        if case .idle = reward {
            buildReward()
        }
    }

    func buildReward() {
        switch reward {
        case .ready, .rendering: return
        case .idle, .failed: break
        }
        reward = .rendering
        Task {
            do {
                reward = .ready(try await store.reward())
            } catch {
                reward = .failed
            }
        }
    }

    private func checkPhoto() async {
        guard let photo else { return }
        let clock = ContinuousClock()
        let showUntil = clock.now.advanced(by: .milliseconds(700))
        do {
            let accepted = try await verifier.accepts(photo)
            try await clock.sleep(until: showUntil)
            if accepted {
                await savePhoto()
            } else {
                review = .rejected
            }
        } catch {
            review = .checkFailed
        }
    }

    private func savePhoto() async {
        guard let photo, let attemptID else { return }
        review = .saving
        do {
            let updatedCount = try await store.record(photo, id: attemptID)
            count = updatedCount
            review = .accepted
            try? await Task.sleep(for: .seconds(1.3))
            goHome()
            if updatedCount == WorkoutProgress.goal {
                showReward()
            }
        } catch {
            review = .saveFailed
        }
    }
}
