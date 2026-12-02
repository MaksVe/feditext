// Copyright © 2021 Metabolist. All rights reserved.

import Mastodon
import SDWebImage
import UIKit
import ViewModels

extension UIView {
  private static let defaultContentsRectSize = CGSize(width: 1, height: 1)

  func setContentsRect(focus: Attachment.Meta.Focus, mediaSize: CGSize) {
    let aspectRatio = mediaSize.width / mediaSize.height
    let viewAspectRatio = bounds.width / bounds.height
    var origin = CGPoint.zero

    if viewAspectRatio > aspectRatio {
      let mediaProportionalHeight = mediaSize.height * bounds.width / mediaSize.width
      let maxPan = (mediaProportionalHeight - bounds.height) / (2 * mediaProportionalHeight)

      origin.y = CGFloat(-(focus.y ?? 0)) * maxPan
    } else {
      let mediaProportionalWidth = mediaSize.width * bounds.height / mediaSize.height
      let maxPan = (mediaProportionalWidth - bounds.width) / (2 * mediaProportionalWidth)

      origin.x = CGFloat(focus.x ?? 0) * maxPan
    }

    layer.contentsRect = CGRect(origin: origin, size: Self.defaultContentsRectSize)
  }

  // http://www.openradar.me/25087688
  var isHiddenStackViewSafe: Bool {
    get { isHidden }
    set {
      if isHidden != newValue {
        isHidden = newValue
        alpha = isHidden ? 0 : 1
      }
    }
  }

  /// Shape an avatar, or a view that frames one, with the user's preferred avatar shape.
  func setAvatarShape(_ shape: AppPreferences.AvatarShape, dimension: CGFloat) {
    switch shape {
    case .roundedSquare:
      layer.cornerRadius = dimension * AppPreferences.AvatarShape.roundedSquareCornerRadiusRatio
      layer.cornerCurve = .continuous
    case .circle:
      layer.cornerRadius = dimension / 2
      layer.cornerCurve = .circular
    }
  }
}

extension AppPreferences.AvatarShape {
  /// Rounded square avatars use this fraction of their dimension as the corner radius.
  fileprivate static let roundedSquareCornerRadiusRatio: CGFloat = 0.22

  /// Clips avatar images to this shape, for places like menus that can't shape a view.
  var imageTransformer: SDImageTransformer { AvatarShapeImageTransformer(shape: self) }
}

/// Unlike `SDImageRoundCornerTransformer`, scales the corner radius with each image's size.
private final class AvatarShapeImageTransformer: NSObject, SDImageTransformer {
  private let shape: AppPreferences.AvatarShape

  init(shape: AppPreferences.AvatarShape) {
    self.shape = shape
  }

  var transformerKey: String { "AvatarShapeImageTransformer(\(shape.rawValue))" }

  func transformedImage(with image: UIImage, forKey key: String) -> UIImage? {
    let dimension = min(image.size.width, image.size.height)
    let radius: CGFloat

    switch shape {
    case .roundedSquare:
      radius = dimension * AppPreferences.AvatarShape.roundedSquareCornerRadiusRatio
    case .circle:
      radius = dimension / 2
    }

    return image.sd_roundedCornerImage(withRadius: radius, corners: .allCorners, borderWidth: 0, borderColor: nil)
  }
}
