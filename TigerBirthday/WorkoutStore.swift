import CoreGraphics
import CoreML
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum WorkoutProgress {
    nonisolated static let goal = 150

    static func portrait(for count: Int) -> String {
        switch count {
        case ...0: "1"
        case 1...20: "2"
        case 21...40: "3"
        case 41...60: "4"
        case 61...80: "5"
        case 81...100: "6"
        case 101...120: "7"
        case 121...149: "8"
        default: "9"
        }
    }
}

enum BirthdayGreeting {
    static func claim(date: Date, calendar: Calendar, defaults: UserDefaults) -> String? {
        guard let day = dayID(date: date, calendar: calendar) else { return nil }
        let key = "lastBirthdayGreetingDay"
        guard defaults.string(forKey: key) != day else { return nil }
        defaults.set(day, forKey: key)
        return day
    }

    static func dayID(date: Date, calendar: Calendar) -> String? {
        let localDate = calendar.dateComponents([.year, .month, .day], from: date)
        guard localDate.month == 12, localDate.day == 18, let year = localDate.year else {
            return nil
        }
        return "\(year)-12-18"
    }
}

actor GymPhotoVerifier {
    func accepts(_ photo: Data) throws -> Bool {
        let image = try WorkoutImage.thumbnail(
            from: CGImageSourceCreateWithData(photo as CFData, nil), maxPixels: 1024
        )

        let request = VNClassifyImageRequest()
        request.revision = VNClassifyImageRequestRevision1
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            // Some configurations cannot run the request on Vision's default accelerator.
            for (stage, devices) in try request.supportedComputeStageDevices {
                if let cpu = devices.first(where: { device in
                    if case .cpu = device { return true }
                    return false
                }) {
                    request.setComputeDevice(cpu, for: stage)
                }
            }
            try VNImageRequestHandler(cgImage: image).perform([request])
        }

        let observations = request.results ?? []
        let equipment = observations.filter {
            ["barbell", "dumbbell", "treadmill"].contains($0.identifier)
        }.map(\.confidence).max() ?? 0
        let gym = observations.first { $0.identifier == "health_club" }?.confidence ?? 0

        // Equipment alone can also appear in a home photo.
        return gym >= 0.45 || (gym >= 0.09 && equipment >= 0.5)
    }
}

enum WorkoutMediaError: Error {
    case invalidPhoto
    case incompleteChallenge
    case cannotCreateReward
}

actor WorkoutStore {
    private let customDirectory: URL?
    private let files = FileManager.default

    init(directory: URL? = nil) {
        self.customDirectory = directory
    }

    func count() throws -> Int {
        try orderedPhotos(in: directory()).count
    }

    func record(_ photo: Data, id: UUID) throws -> Int {
        let folder = try directory()
        let photos = try orderedPhotos(in: folder)
        guard photos.count < WorkoutProgress.goal,
              !photos.contains(where: { $0.id == id }) else {
            return photos.count
        }

        let lastNumber = photos.last?.number ?? 0
        let result = folder.appendingPathComponent("\(lastNumber + 1)-\(id.uuidString).jpg")
        let image = try WorkoutImage.thumbnail(
            from: CGImageSourceCreateWithData(photo as CFData, nil), maxPixels: 1600
        )
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ) else { throw WorkoutMediaError.invalidPhoto }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw WorkoutMediaError.invalidPhoto }
        try (data as Data).write(to: result, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return photos.count + 1
    }

    func reward() throws -> URL {
        let folder = try directory()
        let result = folder.appendingPathComponent("TigerBirthday.gif")
        let photos = try orderedPhotos(in: folder)
        guard photos.count == WorkoutProgress.goal else {
            throw WorkoutMediaError.incompleteChallenge
        }

        if let source = CGImageSourceCreateWithURL(result as CFURL, nil),
           CGImageSourceGetCount(source) == WorkoutProgress.goal,
           CGImageSourceGetStatus(source) == .statusComplete {
            return result
        }
        if files.fileExists(atPath: result.path) {
            try files.removeItem(at: result)
        }

        let pending = folder.appendingPathComponent("reward-in-progress.gif")
        if files.fileExists(atPath: pending.path) {
            try files.removeItem(at: pending)
        }
        defer {
            if files.fileExists(atPath: pending.path) {
                try? files.removeItem(at: pending)
            }
        }

        guard let destination = CGImageDestinationCreateWithURL(
            pending as CFURL, UTType.gif.identifier as CFString, photos.count, nil
        ) else {
            throw WorkoutMediaError.cannotCreateReward
        }

        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        let timing = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]
        ] as CFDictionary

        for photo in photos {
            try autoreleasepool {
                let frame = try makeFrame(from: photo.url)
                CGImageDestinationAddImage(destination, frame, timing)
            }
        }

        guard CGImageDestinationFinalize(destination) else {
            throw WorkoutMediaError.cannotCreateReward
        }
        try files.moveItem(at: pending, to: result)
        return result
    }

    private func directory() throws -> URL {
        let folder: URL
        if let customDirectory {
            folder = customDirectory
        } else {
            let support = try files.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            )
            folder = support.appendingPathComponent("Workouts", isDirectory: true)
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func orderedPhotos(in folder: URL) throws -> [WorkoutPhoto] {
        let urls = try files.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles
        )
        return try urls.compactMap { url -> WorkoutPhoto? in
            guard url.pathExtension == "jpg",
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                return nil
            }

            let name = url.deletingPathExtension().lastPathComponent
            let parts = name.split(separator: "-", maxSplits: 1)
            guard parts.count == 2, let number = Int(parts[0]), number > 0,
                  let id = UUID(uuidString: String(parts[1])) else {
                return nil
            }
            return WorkoutPhoto(number: number, id: id, url: url)
        }.sorted { $0.number < $1.number }
    }

    private func makeFrame(from url: URL) throws -> CGImage {
        let width = 400
        let height = 600
        let photo = try WorkoutImage.thumbnail(
            from: CGImageSourceCreateWithURL(url as CFURL, nil), maxPixels: height
        )
        guard let canvas = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw WorkoutMediaError.invalidPhoto
        }

        let scale = min(Double(width) / Double(photo.width), Double(height) / Double(photo.height))
        let scaledWidth = Double(photo.width) * scale
        let scaledHeight = Double(photo.height) * scale
        canvas.setFillColor(red: 0.08, green: 0.07, blue: 0.08, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        canvas.interpolationQuality = .high
        canvas.draw(photo, in: CGRect(
            x: (Double(width) - scaledWidth) / 2, y: (Double(height) - scaledHeight) / 2,
            width: scaledWidth, height: scaledHeight
        ))
        guard let frame = canvas.makeImage() else { throw WorkoutMediaError.cannotCreateReward }
        return frame
    }

    private struct WorkoutPhoto {
        let number: Int
        let id: UUID
        let url: URL
    }
}

private enum WorkoutImage {
    nonisolated static func thumbnail(from source: CGImageSource?, maxPixels: Int) throws -> CGImage {
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary) else {
            throw WorkoutMediaError.invalidPhoto
        }
        return image
    }
}
