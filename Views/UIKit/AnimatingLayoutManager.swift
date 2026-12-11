// Copyright © 2021 Metabolist. All rights reserved.

import SDWebImage
import UIKit

final class AnimatingLayoutManager: NSLayoutManager {
  weak var view: UIView?

  override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
    // Attachment image bounds are computed while drawing glyphs,
    // so position the image views afterwards. Otherwise a freshly set text
    // won't show its emojis until something else triggers another redraw.
    super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)

    guard let textStorage = textStorage else { return }

    var attachmentImageViews = Set<SDAnimatedImageView>()

    textStorage.enumerateAttribute(
      .attachment,
      in: NSRange(location: 0, length: textStorage.length)
    ) { attachment, _, _ in
      guard let animatedAttachment = attachment as? AnimatedTextAttachment else { return }

      // Keep views for attachments outside the drawn glyph range.
      attachmentImageViews.insert(animatedAttachment.imageView)

      guard let imageBounds = animatedAttachment.imageBounds else { return }

      animatedAttachment.imageView.frame = imageBounds
      animatedAttachment.imageView.contentMode = .scaleAspectFit

      if animatedAttachment.imageView.superview != view {
        view?.addSubview(animatedAttachment.imageView)
      }
    }

    for subview in view?.subviews ?? [] {
      guard let attachmentImageView = subview as? SDAnimatedImageView else { continue }

      if !attachmentImageViews.contains(attachmentImageView) {
        attachmentImageView.removeFromSuperview()
      }
    }
  }
}
