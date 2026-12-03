import Photos
import UIKit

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
}
