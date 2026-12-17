import UIKit

/// 즐겨찾기 변경 결과를 화면 상단에 잠시 표시한다.
@MainActor
final class FavoriteToast {
  /// 현재 화면에 붙어 있는 안내다.
  private weak var currentToast: UIView?
  /// 현재 안내를 숨기는 작업이다.
  private var dismissTask: Task<Void, Never>?

  /// 저장 상태를 안내하고, 연속으로 눌렀을 때는 최신 결과로 교체한다.
  ///
  /// - Parameters:
  ///   - saved: 변경 후 장소가 즐겨찾기에 저장되어 있으면 참.
  ///   - view: 안내를 표시할 화면의 루트 뷰.
  func show(saved: Bool, in view: UIView) {
    self.dismissTask?.cancel()
    self.currentToast?.removeFromSuperview()

    /// 방금 완료된 동작을 설명하는 문구다.
    let message = saved ? "즐겨찾기에 추가했어요" : "즐겨찾기를 취소했어요"
    /// 시스템의 글자 크기 설정을 따르는 안내 레이블이다.
    let label = UILabel()
    label.text = message
    label.textColor = .white
    label.font = RoutusTypography.preferred(.subheadline)
    label.adjustsFontForContentSizeCategory = true
    label.textAlignment = .center
    label.numberOfLines = 0
    label.isAccessibilityElement = false

    /// 글자 주위 여백과 초록색 배경을 제공하는 안내 뷰다.
    let toast = UIStackView(arrangedSubviews: [label])
    toast.backgroundColor = .routusAccent
    toast.isLayoutMarginsRelativeArrangement = true
    toast.directionalLayoutMargins = .init(top: 8, leading: 14, bottom: 8, trailing: 14)
    toast.layer.cornerRadius = 16
    toast.isUserInteractionEnabled = false
    toast.translatesAutoresizingMaskIntoConstraints = false

    view.addSubview(toast)
    NSLayoutConstraint.activate(
      [
        toast.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
        toast.leadingAnchor.constraint(
          greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor,
          constant: 16
        ),
        toast.topAnchor.constraint(
          equalTo: view.safeAreaLayoutGuide.topAnchor,
          constant: 16
        ),
      ]
    )
    self.currentToast = toast
    UIAccessibility.post(notification: .announcement, argument: message)

    self.dismissTask = Task { [weak toast] in
      do {
        try await Task.sleep(for: .seconds(2))
        toast?.removeFromSuperview()
      } catch {
        // 새 안내가 이전 안내를 교체하면 이전 작업을 종료한다.
      }
    }
  }
}
