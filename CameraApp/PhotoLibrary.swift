import Photos
import UIKit
import ImageIO

struct PhotoMetadata {
    var camera: String?
    var lens: String?
    var iso: String?
    var shutter: String?
    var aperture: String?
    var focalLength: String?

    var isEmpty: Bool {
        camera == nil && lens == nil && iso == nil && shutter == nil && aperture == nil && focalLength == nil
    }
}

final class PhotoLibrary: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var assets: [PHAsset] = []
    @Published var latestThumbnail: UIImage?

    private let imageManager = PHCachingImageManager()

    override init() {
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    func requestAccessAndLoad() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            if status == .authorized || status == .limited {
                self.reload()
            }
        }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        reload()
    }

    func reload() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 200

        let result = PHAsset.fetchAssets(with: .image, options: options)
        var list: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in list.append(asset) }

        DispatchQueue.main.async { self.assets = list }

        if let newest = list.first {
            loadImage(newest, size: CGSize(width: 300, height: 300), contentMode: .aspectFill) { image in
                DispatchQueue.main.async { self.latestThumbnail = image }
            }
        } else {
            DispatchQueue.main.async { self.latestThumbnail = nil }
        }
    }

    func loadImage(_ asset: PHAsset,
                   size: CGSize,
                   contentMode: PHImageContentMode,
                   completion: @escaping (UIImage?) -> Void) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        imageManager.requestImage(for: asset,
                                  targetSize: size,
                                  contentMode: contentMode,
                                  options: options) { image, _ in
            completion(image)
        }
    }

    func delete(_ asset: PHAsset) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets([asset] as NSArray)
        }, completionHandler: nil)
    }

    func toggleFavorite(_ asset: PHAsset) {
        let newValue = !asset.isFavorite
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetChangeRequest(for: asset)
            request.isFavorite = newValue
        }, completionHandler: nil)
    }

    func exportFile(for asset: PHAsset, completion: @escaping (URL?) -> Void) {
        let resources = PHAssetResource.assetResources(for: asset)
        let chosen = resources.first(where: { $0.type == .fullSizePhoto })
            ?? resources.first(where: { $0.type == .photo })
            ?? resources.first

        guard let resource = chosen else {
            completion(nil)
            return
        }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileURL = folder.appendingPathComponent(resource.originalFilename)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true

        PHAssetResourceManager.default().writeData(for: resource, toFile: fileURL, options: options) { error in
            DispatchQueue.main.async { completion(error == nil ? fileURL : nil) }
        }
    }

    func loadMetadata(_ asset: PHAsset, completion: @escaping (PhotoMetadata) -> Void) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.version = .current

        imageManager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
            var metadata = PhotoMetadata()

            if let data,
               let source = CGImageSourceCreateWithData(data as CFData, nil),
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {

                let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
                let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]

                metadata.camera = tiff?[kCGImagePropertyTIFFModel] as? String
                metadata.lens = exif?[kCGImagePropertyExifLensModel] as? String

                if let isoList = exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isoList.first {
                    metadata.iso = "\(iso)"
                }
                if let time = exif?[kCGImagePropertyExifExposureTime] as? Double, time > 0 {
                    metadata.shutter = time < 1
                        ? "1/\(Int((1 / time).rounded())) s"
                        : String(format: "%.1f s", time)
                }
                if let fNumber = exif?[kCGImagePropertyExifFNumber] as? Double {
                    metadata.aperture = String(format: "f/%.1f", fNumber)
                }
                if let focal = exif?[kCGImagePropertyExifFocalLength] as? Double {
                    metadata.focalLength = String(format: "%.1f mm", focal)
                }
            }

            DispatchQueue.main.async { completion(metadata) }
        }
    }
}
