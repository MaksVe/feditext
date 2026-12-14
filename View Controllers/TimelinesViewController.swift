// Copyright © 2021 Metabolist. All rights reserved.

import Combine
import SwiftUI
import UIKit
import ViewModels

final class TimelinesViewController: UIPageViewController {
  private let segmentedControl = UISegmentedControl()
  private let timelineViewModels: [CollectionItemsViewModel]
  private let timelineViewControllers: [TableViewController]
  private let viewModel: NavigationViewModel
  private let rootViewModel: RootViewModel
  private var cancellables = Set<AnyCancellable>()

  // Full screen mode state.
  private var fullScreenScrollDirection = AppPreferences.FullScreenScrollDirection.off
  private var barsHidden = false
  private var lastScrollOffsetY: CGFloat?
  private var accumulatedScrollDelta: CGFloat = 0

  init(viewModel: NavigationViewModel, rootViewModel: RootViewModel) {
    self.viewModel = viewModel
    self.rootViewModel = rootViewModel

    var timelineViewModels = [CollectionItemsViewModel]()
    var timelineViewControllers = [TableViewController]()

    for (index, timeline) in viewModel.timelines.enumerated() {
      let viewModel = viewModel.viewModel(timeline: timeline)
      timelineViewModels.append(viewModel)
      timelineViewControllers.append(
        TableViewController(
          viewModel: viewModel,
          rootViewModel: rootViewModel
        )
      )
      segmentedControl.insertSegment(withTitle: timeline.title, at: index, animated: false)
    }

    self.timelineViewModels = timelineViewModels
    self.timelineViewControllers = timelineViewControllers

    super
      .init(
        transitionStyle: .scroll,
        navigationOrientation: .horizontal,
        options: [.interPageSpacing: CGFloat.defaultSpacing]
      )

    if let timelineActionViewModel = timelineViewModels.first?.timelineActionViewModel {
      self.setupTimelineActionBarButtonItem(timelineActionViewModel)
    }
    if let firstViewController = timelineViewControllers.first {
      setViewControllers([firstViewController], direction: .forward, animated: false)
    }

    tabBarItem = UITabBarItem(
      title: NSLocalizedString("main-navigation.timelines", comment: ""),
      image: UIImage(systemName: "newspaper"),
      selectedImage: nil
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    dataSource = self
    delegate = self

    navigationItem.titleView = segmentedControl

    for timelineViewController in timelineViewControllers {
      timelineViewController.scrollObserver = { [weak self] in self?.timelineDidScroll($0) }
      timelineViewController.scrolledToTopObserver = { [weak self] in self?.setBarsHidden(false, animated: true) }
    }

    viewModel.identityContext.$appPreferences
      .map(\.fullScreenScrollDirection)
      .removeDuplicates()
      .sink { [weak self] in
        guard let self = self else { return }

        self.fullScreenScrollDirection = $0
        self.resetScrollTracking()
        if $0 == .off {
          self.setBarsHidden(false, animated: false)
        }
      }
      .store(in: &cancellables)
    segmentedControl.selectedSegmentIndex = 0
    segmentedControl.addAction(
      UIAction { [weak self] _ in
        guard let self = self else { return }

        self.presentedViewController?.dismiss(animated: false)

        guard let currentViewController = self.viewControllers?.first as? TableViewController,
          let currentIndex = self.timelineViewControllers.firstIndex(of: currentViewController),
          self.segmentedControl.selectedSegmentIndex != currentIndex
        else { return }

        // Each timeline starts out with the bars visible.
        self.setBarsHidden(false, animated: true)

        let index = self.segmentedControl.selectedSegmentIndex
        let timelineViewModel = self.timelineViewModels[index]
        let timelineViewController = self.timelineViewControllers[index]

        self.setViewControllers(
          [timelineViewController],
          direction: self.segmentedControl.selectedSegmentIndex > currentIndex ? .forward : .reverse,
          animated: !UIAccessibility.isReduceMotionEnabled
        )

        if let timelineActionViewModel = timelineViewModel.timelineActionViewModel {
          self.setupTimelineActionBarButtonItem(timelineActionViewModel)
        }
      },
      for: .valueChanged
    )
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)

    // Don't leave pushed view controllers or other tabs without their bars.
    setBarsHidden(false, animated: animated)
  }

  private func setupTimelineActionBarButtonItem(_ timelineActionViewModel: TimelineActionViewModel) {
    // Other cases are handled in TableViewController.
    guard case .displayFilter(let displayFilterTimelineActionViewModel) = timelineActionViewModel else { return }

    displayFilterTimelineActionViewModel.$filtering
      .receive(on: DispatchQueue.main)
      .sink { [weak self, weak displayFilterTimelineActionViewModel] filtering in
        self?.navigationItem.rightBarButtonItem = .init(
          title: NSLocalizedString(
            "timelines.display-filter.edit",
            comment: ""
          ),
          image: UIImage(
            systemName: filtering
              ? "line.3.horizontal.decrease.circle.fill"
              : "line.3.horizontal.decrease.circle"
          ),
          primaryAction: .init { [weak self, weak displayFilterTimelineActionViewModel] _ in
            guard let self = self else { return }

            self.presentedViewController?.dismiss(animated: true)

            guard let displayFilterTimelineActionViewModel = displayFilterTimelineActionViewModel
            else { return }

            let hostingController = UIHostingController(
              rootView: EditDisplayFilterView(viewModel: displayFilterTimelineActionViewModel)
            )

            hostingController.modalPresentationStyle = .pageSheet
            if let sheet = hostingController.sheetPresentationController {
              if #available(iOS 16.0, *) {
                sheet.detents = [
                  .custom(resolver: { [weak self] context in
                    guard let self = self else { return .zero }

                    return
                      hostingController.sizeThatFits(
                        in: .init(
                          width: view.frame.width,
                          height: .greatestFiniteMagnitude
                        )
                      )
                      .height
                  })
                ]
              } else {
                sheet.detents = [.medium()]
              }
              sheet.prefersGrabberVisible = true
              sheet.prefersEdgeAttachedInCompactHeight = true
              sheet.prefersScrollingExpandsWhenScrolledToEdge = false
            }
            present(hostingController, animated: true)
          }
        )
      }
      .store(in: &cancellables)
  }
}

// MARK: - Full screen mode

extension TimelinesViewController {
  /// Distance the user must scroll in one direction before the bars toggle, to avoid flicker.
  private static let fullScreenScrollThreshold: CGFloat = 24

  private func resetScrollTracking() {
    lastScrollOffsetY = nil
    accumulatedScrollDelta = 0
  }

  /// Hides the bars when scrolling in the preferred direction, shows them when scrolling the other way
  /// or when reaching the top of the timeline.
  private func timelineDidScroll(_ scrollView: UIScrollView) {
    guard fullScreenScrollDirection != .off,
      // Ignore offscreen timelines (e.g. while paging between them).
      scrollView.window != nil,
      (viewControllers?.first as? TableViewController)?.tableView === scrollView
    else { return }

    let offsetY = scrollView.contentOffset.y
    let minOffsetY = -scrollView.adjustedContentInset.top

    // Always bring the bars back at the top of the timeline.
    if barsHidden, offsetY <= minOffsetY + 1 {
      setBarsHidden(false, animated: true, snapToTopOf: scrollView)
      return
    }

    guard scrollView.isDragging || scrollView.isDecelerating else {
      resetScrollTracking()
      return
    }
    let maxOffsetY = max(
      minOffsetY,
      scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
    )

    // Ignore rubber-banding past the edges, which would otherwise read as a direction change.
    guard offsetY > minOffsetY, offsetY < maxOffsetY else {
      resetScrollTracking()
      return
    }

    guard let lastScrollOffsetY = lastScrollOffsetY else {
      self.lastScrollOffsetY = offsetY
      return
    }

    self.lastScrollOffsetY = offsetY

    let delta = offsetY - lastScrollOffsetY
    if delta == 0 { return }
    if (delta > 0) != (accumulatedScrollDelta > 0) {
      accumulatedScrollDelta = 0
    }
    accumulatedScrollDelta += delta

    guard abs(accumulatedScrollDelta) >= Self.fullScreenScrollThreshold else { return }

    let scrollingDown = accumulatedScrollDelta > 0
    let hide = scrollingDown == (fullScreenScrollDirection == .down)

    // Hiding the top bar shrinks the top inset. If that would put us at the new top,
    // the at-top rule above would immediately show the bars again, so stay visible.
    if hide {
      let topInsetWithoutBars = view.window?.safeAreaInsets.top ?? 0
      guard offsetY > -topInsetWithoutBars + Self.fullScreenScrollThreshold else { return }
    }

    setBarsHidden(hide, animated: true)
  }

  private func setBarsHidden(_ hidden: Bool, animated: Bool, snapToTopOf scrollView: UIScrollView? = nil) {
    guard hidden != barsHidden else { return }

    barsHidden = hidden
    // Insets change when bars toggle; don't mistake that for user scrolling.
    resetScrollTracking()

    navigationController?.setNavigationBarHidden(hidden, animated: animated)
    (tabBarController as? MainNavigationViewController)?.setBarsHidden(hidden, animated: animated)

    // The top inset grows when the bar comes back; keep the first post from sliding under it.
    // While the user is still dragging, the scroll view bounces to the new top on release by itself.
    if let scrollView = scrollView {
      DispatchQueue.main.async {
        guard !scrollView.isTracking else { return }

        let topOffsetY = -scrollView.adjustedContentInset.top
        if scrollView.contentOffset.y > topOffsetY {
          scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: topOffsetY), animated: animated)
        }
      }
    }
  }
}

extension TimelinesViewController: UIPageViewControllerDataSource {
  func pageViewController(
    _ pageViewController: UIPageViewController,
    viewControllerAfter viewController: UIViewController
  ) -> UIViewController? {
    guard
      let timelineViewController = viewController as? TableViewController,
      let index = timelineViewControllers.firstIndex(of: timelineViewController),
      index + 1 < timelineViewControllers.count
    else { return nil }

    return timelineViewControllers[index + 1]
  }

  func pageViewController(
    _ pageViewController: UIPageViewController,
    viewControllerBefore viewController: UIViewController
  ) -> UIViewController? {
    guard
      let timelineViewController = viewController as? TableViewController,
      let index = timelineViewControllers.firstIndex(of: timelineViewController),
      index > 0
    else { return nil }

    return timelineViewControllers[index - 1]
  }
}

extension TimelinesViewController: UIPageViewControllerDelegate {
  func pageViewController(
    _ pageViewController: UIPageViewController,
    didFinishAnimating finished: Bool,
    previousViewControllers: [UIViewController],
    transitionCompleted completed: Bool
  ) {
    presentedViewController?.dismiss(animated: false)

    guard let viewController = viewControllers?.first as? TableViewController,
      let index = timelineViewControllers.firstIndex(of: viewController)
    else { return }

    segmentedControl.selectedSegmentIndex = index

    // Each timeline starts out with the bars visible.
    if completed {
      setBarsHidden(false, animated: true)
    }
    resetScrollTracking()
  }
}

extension TimelinesViewController: ScrollableToTop {
  func scrollToTop(animated: Bool) {
    presentedViewController?.dismiss(animated: false)

    (viewControllers?.first as? TableViewController)?.scrollToTop(animated: animated)
  }
}

extension TimelinesViewController: NavigationHandling {
  func handle(navigation: Navigation) {
    presentedViewController?.dismiss(animated: false)

    (viewControllers?.first as? TableViewController)?.handle(navigation: navigation)
  }
}
