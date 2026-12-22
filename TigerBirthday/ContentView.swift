import SwiftUI

struct ContentView: View {
    @StateObject private var model = TigerGymModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 20) {
                    if model.greetingDay != nil {
                        birthdayScreen
                    } else {
                        switch model.screen {
                        case .home: homeScreen(portraitHeight: max(360, min(500, geometry.size.height * 0.62)))
                        case .instruction: instructionScreen
                        case .review: reviewScreen
                        case .reward: rewardScreen
                        }
                    }
                }
                .frame(maxWidth: 430)
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            RadialGradient(
                colors: [Color(red: 0.26, green: 0.13, blue: 0.13), Theme.background],
                center: .top, startRadius: 8, endRadius: 520
            )
            .ignoresSafeArea()
        }
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .tint(Theme.gold)
        .task { await model.load() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.updateGreeting() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            if scenePhase == .active { model.updateGreeting() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if scenePhase == .active { model.updateGreeting() }
        }
        .fullScreenCover(isPresented: $model.cameraPresented) {
            CameraView(finish: model.captured, cancel: { model.cameraPresented = false })
                .ignoresSafeArea()
        }
        .alert(item: $model.cameraProblem) { problem in
            cameraAlert(for: problem)
        }
    }

    private var birthdayScreen: some View {
        VStack(spacing: 18) {
            Image(.birthdayGift)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 350)
                .clipShape(.rect(cornerRadius: 24))
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(Theme.gold.opacity(0.55), lineWidth: 1)
                }
                .accessibilityHidden(true)
            title("Тигран,\nс днём рождения!")
            BirthdaySwipeControl(onComplete: model.dismissGreeting)
        }
        .accessibilityIdentifier("birthdayScreen")
    }

    private func homeScreen(portraitHeight: CGFloat) -> some View {
        VStack(spacing: 18) {
            Text("Tiger Gym")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(Theme.gold)
                .accessibilityAddTraits(.isHeader)

            if let count = model.count {
                portrait(WorkoutProgress.portrait(for: count), height: portraitHeight)
                progressCard(count: count)
                if count < WorkoutProgress.goal {
                    primaryButton("Зафиксировать тренировку", icon: "camera.fill") {
                        model.startWorkout()
                    }
                } else {
                    primaryButton("Посмотреть награду", icon: "gift.fill") {
                        model.showReward()
                    }
                }
            } else if model.loadFailed {
                Text("Не удалось загрузить тренировки.")
                primaryButton("Повторить", icon: "arrow.clockwise") {
                    Task { await model.load() }
                }
            } else {
                ProgressView("Загружаем тренировки")
            }
        }
        .accessibilityIdentifier("homeScreen")
    }

    private var instructionScreen: some View {
        VStack(spacing: 18) {
            backButton
            Image(systemName: "camera.aperture")
                .font(.system(size: 50, weight: .light))
                .foregroundStyle(Theme.gold)
                .padding(.top, 14)
                .accessibilityHidden(true)
            title("Фото в зале")
            Text("Сфотографируйтесь в зале в позе «бицепс сбоку». Оставьте в кадре часть зала или оборудование.")
                .font(.body)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            primaryButton("Открыть камеру", icon: "camera.fill") {
                Task { await model.openCamera() }
            }
            .disabled(model.requestingCamera)
        }
    }

    private var reviewScreen: some View {
        VStack(spacing: 18) {
            if let image = model.preview {
                if model.review == .rejected {
                    Button(action: model.tapRejectedPhoto) {
                        reviewPhoto(image)
                    }
                    .buttonStyle(.plain)
                } else {
                    reviewPhoto(image)
                }
            }

            switch model.review {
            case .checking:
                title("Проверяем фото")
                ProgressView()
                    .accessibilityLabel("Проверка фото")
            case .saving:
                title("Сохраняем тренировку")
                ProgressView()
            case .accepted:
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.green)
                    .accessibilityHidden(true)
                title("Тренировка засчитана")
            case .rejected:
                title("Зал не распознан")
                Text("Попробуйте переснять фото так, чтобы было видно тренажёры или гантели.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.muted)
                retakeButton
                backButton
            case .checkFailed:
                title("Не удалось проверить фото")
                primaryButton("Повторить проверку", icon: "arrow.clockwise") { model.retryCheck() }
                retakeButton
                backButton
            case .saveFailed:
                title("Не удалось сохранить тренировку")
                primaryButton("Повторить сохранение", icon: "arrow.clockwise") { model.retrySave() }
                backButton
            }
        }
    }

    private var rewardScreen: some View {
        VStack(spacing: 18) {
            backButton
            Image(systemName: "trophy.fill")
                .font(.system(size: 38))
                .foregroundStyle(Theme.gold)
                .accessibilityHidden(true)
            title("Поздравляем,\nполучите свою награду")

            switch model.reward {
            case .idle, .rendering:
                ProgressView("Собираем GIF из 150 фотографий")
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 140)
            case let .ready(url):
                GIFView(url: url, animate: scenePhase == .active && !reduceMotion)
                    .frame(maxWidth: 300)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Награда из фотографий 150 тренировок")
            case .failed:
                Text("Не удалось создать GIF.")
                    .foregroundStyle(Theme.muted)
                primaryButton("Повторить", icon: "arrow.clockwise") { model.buildReward() }
            }
        }
    }

    private func portrait(_ name: String, height: CGFloat) -> some View {
        GeometryReader { geometry in
            ZStack {
                Image(name)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: height)
                    .clipped()
                    .blur(radius: 22)
                    .overlay(Theme.background.opacity(0.5))
                    .accessibilityHidden(true)

                Image(name)
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(geometry.size.width, height * 276 / 608), height: height)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black, location: 0.07),
                                .init(color: .black, location: 0.93),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
            }
            .clipped()
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.gold.opacity(0.55), lineWidth: 1)
        }
        .accessibilityLabel("Текущий образ Тиграна")
    }

    private func progressCard(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Тренировки")
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 10)
                Text("\(count) из \(WorkoutProgress.goal)")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
            }
            ProgressView(value: Double(count), total: Double(WorkoutProgress.goal))
                .progressViewStyle(.linear)
                .accessibilityHidden(true)
        }
        .padding(16)
        .background(Theme.panel, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.gold.opacity(0.23)) }
        .accessibilityElement(children: .combine)
    }

    private func reviewPhoto(_ image: UIImage) -> some View {
        let color = model.review == .accepted ? Theme.green : Theme.gold
        return Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: 370)
            .clipShape(.rect(cornerRadius: 18))
            .padding(4)
            .background(Theme.panel, in: .rect(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(color, lineWidth: model.review == .accepted ? 3 : 1)
            }
            .accessibilityLabel("Фото тренировки")
    }

    private var retakeButton: some View {
        primaryButton("Переснять фото", icon: "camera.fill") {
            Task { await model.openCamera() }
        }
        .disabled(model.requestingCamera)
    }

    private var backButton: some View {
        Button(action: model.goHome) {
            Label("На главный экран", systemImage: "chevron.left")
                .font(.callout.weight(.semibold))
                .frame(minHeight: 44)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.gold)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(.largeTitle, design: .serif, weight: .bold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func primaryButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 12)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .foregroundStyle(Theme.background)
    }

    private func cameraAlert(for problem: TigerGymModel.CameraProblem) -> Alert {
        switch problem {
        case .denied:
            Alert(
                title: Text("Нет доступа к камере"),
                message: Text("Разрешите Tiger Gym использовать камеру в настройках iOS."),
                primaryButton: .default(Text("Открыть настройки")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                },
                secondaryButton: .cancel(Text("Закрыть"))
            )
        case .unavailable:
            Alert(title: Text("Камера недоступна"), dismissButton: .default(Text("Закрыть")))
        case .captureFailed:
            Alert(title: Text("Не удалось получить фото"), dismissButton: .default(Text("Закрыть")))
        }
    }
}

private struct BirthdaySwipeControl: View {
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var height = 62.0
    @GestureState private var dragDistance: CGFloat?

    private let inset = 5.0

    var body: some View {
        GeometryReader { geometry in
            let thumbSize = min(height - 2 * inset, 72)
            let travel = max(0, geometry.size.width - thumbSize - 2 * inset)
            let offset = min(max(dragDistance ?? 0, 0), travel)
            let progress = travel > 0 ? offset / travel : 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.panel)

                Capsule()
                    .fill(Theme.gold.opacity(0.32))
                    .frame(width: thumbSize + offset + 2 * inset)

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Text("Открыть приложение")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right.2")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.gold)
                }
                .padding(.leading, thumbSize + 2 * inset + 8)
                .padding(.trailing, 16)
                .opacity(1 - progress)
                .allowsHitTesting(false)

                Capsule()
                    .strokeBorder(Theme.gold.opacity(0.65))
                    .allowsHitTesting(false)

                Image(systemName: "arrow.right")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.background)
                    .frame(width: thumbSize, height: thumbSize)
                    .background(Theme.gold, in: Circle())
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 7, coordinateSpace: .global)
                            .updating($dragDistance) { value, distance, _ in
                                distance = value.translation.width
                            }
                            .onEnded { value in
                                let width = value.translation.width
                                if travel > 0, width >= travel - 8, width > abs(value.translation.height) {
                                    onComplete()
                                }
                            }
                    )
                    .offset(x: inset + offset)
                    .animation(dragDistance == nil && !reduceMotion ? .easeOut(duration: 0.22) : nil,
                               value: dragDistance)
            }
        }
        .frame(height: height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Перейти в приложение")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onComplete)
    }
}

private enum Theme {
    static let background = Color(red: 0.09, green: 0.07, blue: 0.08)
    static let panel = Color(red: 0.20, green: 0.11, blue: 0.12)
    static let gold = Color(red: 0.94, green: 0.72, blue: 0.39)
    static let text = Color(red: 0.99, green: 0.92, blue: 0.82)
    static let muted = Color(red: 0.84, green: 0.74, blue: 0.67)
    static let green = Color(red: 0.42, green: 0.84, blue: 0.55)
}
