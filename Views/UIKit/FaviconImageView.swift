// Copyright © 2026 Metabolist. All rights reserved.

import SDWebImage
import UIKit

/// Pleroma-style instance favicon shown after an account handle, sized to one line of the given text style.
final class FaviconImageView: UIImageView {
  private let textStyle: UIFont.TextStyle

  init(textStyle: UIFont.TextStyle) {
    self.textStyle = textStyle

    super.init(frame: .zero)

    contentMode = .scaleAspectFit
    isHidden = true
    // Decorative: the instance domain is already part of the account handle.
    isAccessibilityElement = false
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .horizontal)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var intrinsicContentSize: CGSize {
    let lineHeight = UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traitCollection).lineHeight

    return .init(width: lineHeight, height: lineHeight)
  }

  override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
    super.traitCollectionDidChange(previousTraitCollection)

    if traitCollection.preferredContentSizeCategory != previousTraitCollection?.preferredContentSizeCategory {
      invalidateIntrinsicContentSize()
    }
  }

  func setFavicon(_ url: URL?) {
    isHidden = url == nil
    sd_setImage(with: url) { [weak self] image, _, _, imageURL in
      // Hide broken favicons, ignoring callbacks for URLs this view has since moved on from.
      guard let self = self, imageURL == self.sd_imageURL else { return }

      self.isHidden = image == nil
    }
  }
}
