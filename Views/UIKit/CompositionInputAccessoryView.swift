// Copyright © 2020 Metabolist. All rights reserved.

import AVFoundation
import Combine
import Mastodon
import ServiceLayer
import UIKit
import ViewModels

final class CompositionInputAccessoryView: UIView {
  let tagForInputView = UUID().hashValue
  let autocompleteSelections: AnyPublisher<String, Never>

  private let viewModel: CompositionViewModel
  private let parentViewModel: ComposeStatusViewModel
  private let toolbar = UIToolbar()
  private let autocompleteCollectionView = UICollectionView(
    frame: .zero,
    collectionViewLayout: CompositionInputAccessoryView.autocompleteLayout()
  )
  private let autocompleteDataSource: AutocompleteDataSource
  private let autocompleteCollectionViewHeightConstraint: NSLayoutConstraint
  private let autocompleteSelectionsSubject = PassthroughSubject<String, Never>()
  private var cancellables = Set<AnyCancellable>()

  init(
    viewModel: CompositionViewModel,
    parentViewModel: ComposeStatusViewModel,
    autocompleteQueryPublisher: AnyPublisher<String?, Never>
  ) {
    self.viewModel = viewModel
    self.parentViewModel = parentViewModel
    autocompleteDataSource = AutocompleteDataSource(
      collectionView: autocompleteCollectionView,
      queryPublisher: autocompleteQueryPublisher,
      parentViewModel: parentViewModel
    )
    autocompleteCollectionViewHeightConstraint =
      autocompleteCollectionView.heightAnchor.constraint(equalToConstant: .hairline)
    autocompleteSelections = autocompleteSelectionsSubject.eraseToAnyPublisher()

    super
      .init(
        frame: .init(
          origin: .zero,
          size: .init(
            width: UIScreen.main.bounds.width,
            height: .minimumButtonDimension + Self.toolbarBottomPadding
          )
        )
      )

    initialSetup()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToSuperview() {
    super.didMoveToSuperview()

    layoutIfNeeded()
  }
}

extension CompositionInputAccessoryView {
  fileprivate static let autocompleteCollectionViewMaxHeight: CGFloat = 150

  /// Since iOS 26 the keyboard is a floating Liquid Glass panel with rounded top corners
  /// that visually encroaches on the bottom of the input accessory view,
  /// so keep the toolbar clear of it.
  fileprivate static var toolbarBottomPadding: CGFloat {
    if #available(iOS 26, *) {
      return .defaultSpacing
    } else {
      return 0
    }
  }

  /// A borderless button styled like a plain bar button item, for use inside the custom-view bar item.
  ///
  /// The compose options are plain buttons in a single custom-view bar item rather than separate bar button items,
  /// so that since iOS 26 they reliably share one Liquid Glass capsule:
  /// the toolbar otherwise splits some items into capsules of their own regardless of grouping hints,
  /// and the extra width pushes other items into the toolbar's overflow menu.
  fileprivate static func toolbarButton(systemImageName: String) -> UIButton {
    var configuration = UIButton.Configuration.plain()

    configuration.baseForegroundColor = .label
    configuration.image = UIImage(systemName: systemImageName)
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)
    configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)

    let button = UIButton(configuration: configuration)

    button.heightAnchor.constraint(equalToConstant: .minimumButtonDimension).isActive = true
    button.widthAnchor.constraint(greaterThanOrEqualToConstant: .minimumButtonDimension).isActive = true

    return button
  }

  /// This constraint is applied by iOS when this view is set as an input accessory view, and controls its total height.
  fileprivate var heightConstraint: NSLayoutConstraint? {
    // iOS 18+
    constraints.first(where: { $0.identifier == "accessoryHeight" })
      // iOS 15–17
      ?? superview?.constraints.first(where: { $0.identifier == "accessoryHeight" })
  }

  // swiftlint:disable:next function_body_length
  fileprivate func initialSetup() {
    autoresizingMask = .flexibleHeight

    addSubview(autocompleteCollectionView)
    autocompleteCollectionView.translatesAutoresizingMaskIntoConstraints = false
    autocompleteCollectionView.alwaysBounceVertical = false
    autocompleteCollectionView.backgroundColor = .clear
    autocompleteCollectionView.layer.cornerRadius = .defaultCornerRadius
    autocompleteCollectionView.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMinXMinYCorner]
    autocompleteCollectionView.dataSource = autocompleteDataSource
    autocompleteCollectionView.delegate = self

    let autocompleteBackgroundView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))

    autocompleteCollectionView.backgroundView = autocompleteBackgroundView

    addSubview(toolbar)
    toolbar.translatesAutoresizingMaskIntoConstraints = false
    toolbar.setContentCompressionResistancePriority(.required, for: .vertical)

    NSLayoutConstraint.activate([
      autocompleteCollectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
      autocompleteCollectionView.topAnchor.constraint(equalTo: topAnchor),
      autocompleteCollectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
      autocompleteCollectionView.bottomAnchor.constraint(equalTo: toolbar.topAnchor),
      toolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
      toolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
      toolbar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.toolbarBottomPadding),
      toolbar.heightAnchor.constraint(equalToConstant: .minimumButtonDimension),
      autocompleteCollectionViewHeightConstraint,
    ])

    var attachmentActions = [
      UIAction(
        title: NSLocalizedString("compose.browse", comment: ""),
        image: UIImage(systemName: "ellipsis")
      ) { [weak self] _ in
        guard let self = self else { return }

        self.parentViewModel.presentDocumentPicker(viewModel: self.viewModel)
      },
      UIAction(
        title: NSLocalizedString("compose.photo-library", comment: ""),
        image: UIImage(systemName: "rectangle.on.rectangle")
      ) { [weak self] _ in
        guard let self = self else { return }

        self.parentViewModel.presentMediaPicker(viewModel: self.viewModel)
      },
    ]

    #if !IS_SHARE_EXTENSION
      attachmentActions.insert(
        UIAction(
          title: NSLocalizedString("compose.take-photo-or-video", comment: ""),
          image: UIImage(systemName: "camera.fill")
        ) { [weak self] _ in
          guard let self = self else { return }

          self.parentViewModel.presentCamera(viewModel: self.viewModel)
        },
        at: 1
      )
    #endif

    let attachmentButton = Self.toolbarButton(systemImageName: "paperclip")

    attachmentButton.menu = UIMenu(children: attachmentActions)
    attachmentButton.showsMenuAsPrimaryAction = true
    attachmentButton.accessibilityLabel =
      NSLocalizedString("compose.attachments-button.accessibility-label", comment: "")

    let pollButton = Self.toolbarButton(systemImageName: "chart.bar.xaxis")

    pollButton.addAction(
      UIAction { [weak self] _ in self?.viewModel.displayPoll.toggle() },
      for: .primaryActionTriggered
    )
    pollButton.accessibilityLabel = NSLocalizedString("compose.poll-button.accessibility-label", comment: "")

    let visibilityButton = Self.toolbarButton(systemImageName: parentViewModel.visibility.systemImageName)

    // Build the menu each time it opens: rebuilding it from `@Published` sinks would read
    // the view model's properties in `willSet`, before they change, so the checkmarks lagged one choice behind.
    visibilityButton.menu = UIMenu(children: [
      UIDeferredMenuElement.uncached { [weak self] completion in
        completion(self?.visibilityMenu().children ?? [])
      }
    ])
    visibilityButton.showsMenuAsPrimaryAction = true
    visibilityButton.isEnabled = parentViewModel.canChangeVisibility

    let contentWarningButton = Self.toolbarButton(systemImageName: "exclamationmark.triangle")

    contentWarningButton.addAction(
      UIAction { [weak self] _ in self?.viewModel.displayContentWarning.toggle() },
      for: .primaryActionTriggered
    )
    contentWarningButton.accessibilityLabel =
      NSLocalizedString("status.content-warning.accessibility", comment: "")

    viewModel.$displayContentWarning
      .sink {
        // A filled icon shows that the content warning is on.
        if $0 {
          contentWarningButton.configuration?.image = UIImage(systemName: "exclamationmark.triangle.fill")
          contentWarningButton.accessibilityHint =
            NSLocalizedString("compose.content-warning-button.remove", comment: "")
        } else {
          contentWarningButton.configuration?.image = UIImage(systemName: "exclamationmark.triangle")
          contentWarningButton.accessibilityHint =
            NSLocalizedString("compose.content-warning-button.add", comment: "")
        }
      }
      .store(in: &cancellables)

    // Less frequently used options, such as the post language.
    let moreButton = Self.toolbarButton(systemImageName: "slider.horizontal.3")

    moreButton.showsMenuAsPrimaryAction = true
    moreButton.accessibilityLabel = NSLocalizedString("compose.more-button.accessibility-label", comment: "")

    viewModel.$language
      .sink { [weak self] in moreButton.menu = self?.moreMenu(selectedTag: $0) }
      .store(in: &cancellables)

    let emojiButton = Self.toolbarButton(systemImageName: "face.smiling")

    emojiButton.addAction(
      UIAction { [weak self] _ in
        guard let self = self else { return }

        self.parentViewModel.presentEmojiPicker(tag: self.tagForInputView)
      },
      for: .primaryActionTriggered
    )
    emojiButton.accessibilityLabel = NSLocalizedString("compose.emoji-button", comment: "")

    var optionButtons = [attachmentButton]
    if parentViewModel.canAttachPoll {
      optionButtons.append(pollButton)
    }
    optionButtons += [visibilityButton, contentWarningButton, emojiButton, moreButton]

    let optionsStackView = UIStackView(arrangedSubviews: optionButtons)

    optionsStackView.axis = .horizontal
    optionsStackView.alignment = .center
    if #unavailable(iOS 26) {
      // Without a shared Liquid Glass capsule, keep the buttons visually separate.
      optionsStackView.spacing = .defaultSpacing
    }

    let optionsItem = UIBarButtonItem(customView: optionsStackView)

    let addButton = UIBarButtonItem(
      image: UIImage(systemName: "plus.circle.fill"),
      primaryAction: UIAction { [weak self] _ in
        guard let self = self else { return }

        self.parentViewModel.insert(after: self.viewModel)
      }
    )

    switch parentViewModel.identityContext.appPreferences.statusWord {
    case .toot:
      addButton.accessibilityLabel =
        NSLocalizedString("compose.add-button-accessibility-label.toot", comment: "")
    case .post:
      addButton.accessibilityLabel =
        NSLocalizedString("compose.add-button-accessibility-label.post", comment: "")
    }

    toolbar.items = [
      optionsItem,
      UIBarButtonItem.flexibleSpace(),
      addButton,
    ]

    viewModel.$canAddAttachment
      .sink { attachmentButton.isEnabled = $0 }
      .store(in: &cancellables)

    viewModel.$attachmentViewModels
      .combineLatest(viewModel.$attachmentUploadViewModels)
      .sink { pollButton.isEnabled = $0.isEmpty && $1.isEmpty }
      .store(in: &cancellables)

    viewModel.$isPostable
      .sink { addButton.isEnabled = $0 }
      .store(in: &cancellables)

    self.autocompleteCollectionView.publisher(for: \.contentSize)
      .map(\.height)
      .removeDuplicates()
      .throttle(for: .seconds(TimeInterval.shortAnimationDuration), scheduler: DispatchQueue.main, latest: true)
      .sink { [weak self] height in
        UIView.animate(withDuration: .zeroIfReduceMotion(.shortAnimationDuration)) {
          self?.setAutocompleteCollectionViewHeight(height)
        }
      }
      .store(in: &cancellables)

    parentViewModel.$visibility
      .sink {
        visibilityButton.configuration?.image = UIImage(systemName: $0.systemImageName)
        visibilityButton.accessibilityLabel = String.localizedStringWithFormat(
          NSLocalizedString("compose.visibility-button.accessibility-label-%@", comment: ""),
          $0.title ?? ""
        )
      }
      .store(in: &cancellables)
  }
}

extension CompositionInputAccessoryView: UICollectionViewDelegate {
  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    collectionView.deselectItem(at: indexPath, animated: true)

    guard let item = autocompleteDataSource.itemIdentifier(for: indexPath) else { return }

    switch item {
    case .account(let account):
      autocompleteSelectionsSubject.send("@".appending(account.acct))
    case .tag(let tag):
      autocompleteSelectionsSubject.send("#".appending(tag.name))
    case .emoji(let emoji):
      let escaped = emoji.applyingDefaultSkinTone(identityContext: parentViewModel.identityContext).escaped

      autocompleteSelectionsSubject.send(escaped)
      autocompleteDataSource.updateUse(emoji: emoji)
    }

    UISelectionFeedbackGenerator().selectionChanged()

    // To dismiss without waiting for the throttle
    UIView.animate(withDuration: .zeroIfReduceMotion(.shortAnimationDuration)) {
      self.setAutocompleteCollectionViewHeight(.hairline)
    }
  }

  func collectionView(
    _ collectionView: UICollectionView,
    contextMenuConfigurationForItemAt indexPath: IndexPath,
    point: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard let item = autocompleteDataSource.itemIdentifier(for: indexPath),
      case .emoji(let emojiItem) = item,
      case .system(let emoji, _) = emojiItem,
      !emoji.skinToneVariations.isEmpty
    else { return nil }

    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
      UIMenu(
        children: ([emoji] + emoji.skinToneVariations)
          .map { skinToneVariation in
            UIAction(title: skinToneVariation.emoji) { [weak self] _ in
              self?.autocompleteSelectionsSubject.send(skinToneVariation.emoji)
              self?.autocompleteDataSource.updateUse(emoji: emojiItem)
            }
          }
      )
    }
  }
}

extension CompositionInputAccessoryView {
  fileprivate static func autocompleteLayout() -> UICollectionViewLayout {
    var listConfig = UICollectionLayoutListConfiguration(appearance: .plain)

    listConfig.backgroundColor = .clear

    return UICollectionViewCompositionalLayout { index, environment -> NSCollectionLayoutSection? in
      guard let autocompleteSection = AutocompleteSection(rawValue: index) else { return nil }

      switch autocompleteSection {
      case .search:
        return .list(using: listConfig, layoutEnvironment: environment)
      case .emoji:
        let itemSize = NSCollectionLayoutSize(
          widthDimension: .fractionalWidth(1.0),
          heightDimension: .fractionalHeight(1.0)
        )
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let groupSize = NSCollectionLayoutSize(
          widthDimension: .absolute(.minimumButtonDimension),
          heightDimension: .absolute(.minimumButtonDimension)
        )
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)

        section.interGroupSpacing = .defaultSpacing
        section.orthogonalScrollingBehavior = .continuous
        section.contentInsets = NSDirectionalEdgeInsets(
          top: .compactSpacing,
          leading: .compactSpacing,
          bottom: .compactSpacing,
          trailing: .compactSpacing
        )

        return section
      }
    }
  }

  /// Return a menu with visibility options and (if available) interaction controls.
  fileprivate func visibilityMenu() -> UIMenu {
    var groups = [UIMenuElement]()

    let visibilityGroup = UIMenu(
      options: .displayInline,
      children: Status.Visibility
        .allSupportedCases(parentViewModel.identityContext.apiCapabilities)
        .reversed()
        .map { visibility in
          UIAction(
            title: visibility.title ?? "",
            image: UIImage(systemName: visibility.systemImageName),
            discoverabilityTitle: visibility.description,
            state: visibility == parentViewModel.visibility ? .on : .off
          ) { [weak self] _ in
            self?.parentViewModel.visibility = visibility
          }
        }
    )
    groups.append(visibilityGroup)

    var interactionOptions = [UIMenuElement]()

    if parentViewModel.canPostNonFederated,
      let federated = parentViewModel.federated
    {
      interactionOptions.append(
        UIAction(
          title: NSLocalizedString("status.interaction.federated", comment: ""),
          image: UIImage(systemName: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left"),
          discoverabilityTitle: NSLocalizedString("status.interaction.federated.description", comment: ""),
          state: federated ? .on : .off
        ) { [weak self] _ in
          self?.parentViewModel.federated = !federated
        }
      )
    }

    if parentViewModel.canPostNonReplyable,
      let replyable = parentViewModel.replyable
    {
      interactionOptions.append(
        UIAction(
          title: NSLocalizedString("status.interaction.replyable", comment: ""),
          image: UIImage(systemName: "bubble.right"),
          discoverabilityTitle: NSLocalizedString("status.interaction.federated.replyable", comment: ""),
          state: replyable ? .on : .off
        ) { [weak self] _ in
          self?.parentViewModel.replyable = !replyable
        }
      )
    }

    if parentViewModel.canPostNonBoostable,
      let boostable = parentViewModel.boostable
    {
      interactionOptions.append(
        UIAction(
          title: NSLocalizedString("status.interaction.boostable", comment: ""),
          image: UIImage(systemName: "arrow.2.squarepath"),
          discoverabilityTitle: NSLocalizedString("status.interaction.federated.boostable", comment: ""),
          state: boostable ? .on : .off
        ) { [weak self] _ in
          self?.parentViewModel.boostable = !boostable
        }
      )
    }

    if parentViewModel.canPostNonLikeable,
      let likeable = parentViewModel.likeable
    {
      interactionOptions.append(
        UIAction(
          title: NSLocalizedString("status.interaction.likeable", comment: ""),
          image: UIImage(systemName: "star"),
          discoverabilityTitle: NSLocalizedString("status.interaction.federated.likeable", comment: ""),
          state: likeable ? .on : .off
        ) { [weak self] _ in
          self?.parentViewModel.likeable = !likeable
        }
      )
    }

    if !interactionOptions.isEmpty {
      let interactionGroup = UIMenu(
        options: .displayInline,
        children: interactionOptions.reversed()
      )
      groups.append(interactionGroup)
    }

    return UIMenu(children: groups.reversed())
  }

  /// Menu for less frequently used compose options.
  fileprivate func moreMenu(selectedTag: PrefsLanguage.Tag?) -> UIMenu {
    UIMenu(children: [languageMenu(selectedTag: selectedTag)])
  }

  /// Language submenu, showing the selected language (if any) as its subtitle.
  fileprivate func languageMenu(selectedTag: PrefsLanguage.Tag?) -> UIMenu {
    UIMenu(
      title: NSLocalizedString("compose.language-menu", comment: ""),
      subtitle: selectedTag.map { PrefsLanguage(tag: $0).localized }
        ?? NSLocalizedString("compose.language-button.accessibility-label-not-selected", comment: ""),
      image: UIImage(systemName: "translate"),
      children: parentViewModel.postingLanguages.reversed()
        .map { prefsLanguage in
          UIAction(
            title: prefsLanguage.localized,
            discoverabilityTitle: prefsLanguage.localized,
            state: prefsLanguage.tag == selectedTag ? .on : .off
          ) { [weak self] _ in
            self?.viewModel.language = prefsLanguage.tag
          }
        }
    )
  }

  fileprivate func setAutocompleteCollectionViewHeight(_ height: CGFloat) {
    let autocompleteCollectionViewHeight = min(max(height, .hairline), Self.autocompleteCollectionViewMaxHeight)

    autocompleteCollectionViewHeightConstraint.constant = autocompleteCollectionViewHeight
    autocompleteCollectionView.alpha = autocompleteCollectionViewHeightConstraint.constant == .hairline ? 0 : 1

    heightConstraint?.constant =
      .minimumButtonDimension + Self.toolbarBottomPadding + autocompleteCollectionViewHeight
    updateConstraints()
    superview?.superview?.layoutIfNeeded()
  }
}
