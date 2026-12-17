import UIKit

/// 지도에 표시한 도보 경로를 출발지부터 순서대로 보여주는 하단 시트다.
final class WalkingRouteDetailsViewController: UIViewController {
  /// 총거리와 예상 도보 시간을 표시한다.
  @IBOutlet private weak var summaryLabel: UILabel!
  /// 이동 순서대로 구간과 안내 문구를 표시한다.
  @IBOutlet private weak var tableView: UITableView!
  /// 시트를 닫고 기존 길안내를 시작한다.
  @IBOutlet private weak var startButton: UIButton!

  /// 시트를 열기 전에 전달받은 경로 정보다.
  var details: WalkingRouteDetails!
  /// 시트가 닫힌 뒤 실행할 안내 시작 동작이다.
  var onStart: (() -> Void)?

  /// 요약과 목록을 설정하고 안내 시작 가능 여부를 반영한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.view.backgroundColor = DirectionsPalette.surface
    self.view.layer.cornerRadius = 22
    self.view.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    self.view.clipsToBounds = true
    self.summaryLabel.text = self.details.summary
    self.summaryLabel.textColor = DirectionsPalette.textGreen
    self.tableView.backgroundColor = .clear
    self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Step")
    self.tableView.rowHeight = UITableView.automaticDimension
    self.tableView.estimatedRowHeight = 64
    self.tableView.dataSource = self
    self.startButton.configuration?.baseBackgroundColor = DirectionsPalette.buttonGreen
    self.startButton.isEnabled = self.onStart != nil
  }

  /// 손잡이를 누르면 기본 높이와 확장 높이를 전환한다.
  @IBAction private func toggleHeight() {
    (self.presentationController as? RouteDetailsPresentationController)?.toggleHeight()
  }

  /// 지도의 표시 범위와 경로를 그대로 두고 시트만 닫는다.
  @IBAction private func closeDetails() {
    self.dismiss(animated: true)
  }

  /// 시트가 사라진 뒤 길찾기 화면과 동일한 절차로 현재 위치를 다시 확인한다.
  @IBAction private func startGuidance() {
    guard let onStart = self.onStart else { return }
    self.startButton.isEnabled = false
    self.dismiss(animated: false, completion: onStart)
  }
}

/// 도보 경로의 시작점, 구간별 동작과 도착지를 목록으로 구성한다.
extension WalkingRouteDetailsViewController: UITableViewDataSource {
  /// 구간 안내가 없을 때도 두 끝점을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 경로 상세 목록이다.
  ///   - section: 목록의 구역 번호다.
  /// - Returns: 출발지와 도착지를 포함한 전체 행 수다.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return max(2, self.details.steps.count + 1)
  }

  /// 각 구간에 거리, 진행 방향과 제공자가 알려 준 세부 내용을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 행을 재사용할 목록이다.
  ///   - indexPath: 이동 순서에 해당하는 행의 위치다.
  /// - Returns: 해당 구간의 설명과 아이콘을 담은 셀이다.
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    /// 출발지부터 순서대로 표시할 행이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "Step", for: indexPath)
    /// 긴 지명과 보행 안내를 여러 줄로 표시하는 기본 목록 형식이다.
    var content = cell.defaultContentConfiguration()
    content.textProperties.font = RoutusTypography.preferred(
      .headline,
      compatibleWith: self.traitCollection
    )
    content.secondaryTextProperties.font = RoutusTypography.preferred(
      .subheadline,
      compatibleWith: self.traitCollection
    )
    content.textProperties.numberOfLines = 0
    content.secondaryTextProperties.numberOfLines = 0
    content.secondaryTextProperties.color = .secondaryLabel
    content.imageProperties.tintColor = DirectionsPalette.textGreen
    content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
    content.directionalLayoutMargins = .init(top: 14, leading: 20, bottom: 14, trailing: 20)

    if indexPath.row == 0 {
      content.text = "출발"
      content.secondaryText = self.details.origin
      content.image = UIImage(systemName: "location.circle.fill")
    } else if self.details.steps.isEmpty {
      content.text = "도착"
      content.secondaryText = self.details.destination
      content.image = UIImage(systemName: "flag.checkered")
    } else {
      /// 첫 행은 출발지이므로 구간 번호는 행 번호보다 하나 작다.
      let step = self.details.steps[indexPath.row - 1]
      content.text = step.title
      content.image = UIImage(systemName: step.direction.symbolName)
      if step.direction == .destination {
        content.secondaryText = self.details.destination
      } else if step.detail != step.title && step.detail != step.direction.rawValue {
        content.secondaryText = step.detail
      }
    }
    cell.backgroundColor = .clear
    cell.contentConfiguration = content
    return cell
  }
}

/// 실시간 안내와 상세 목록에서 같은 방향 아이콘을 사용한다.
extension WalkingInstruction.Direction {
  /// 이동 방향을 나타내는 시스템 이미지 이름이다.
  var symbolName: String {
    switch self {
    case .left: return "arrow.turn.up.left"
    case .right: return "arrow.turn.up.right"
    case .reverse: return "arrow.uturn.down"
    case .straight: return "arrow.up"
    case .destination: return "flag.checkered"
    }
  }
}

/// 경로 상세에만 화면의 전체 너비를 사용하는 하단 시트를 적용한다.
extension WalkingRouteDetailsViewController: UIViewControllerTransitioningDelegate {
  /// 길찾기 지도를 배경에 유지하는 시트의 표시 방식을 만든다.
  ///
  /// - Parameters:
  ///   - presented: 경로 상세 화면이다.
  ///   - presenting: 상세 화면을 표시하는 길찾기 화면이다.
  ///   - source: 전환을 요청한 화면이다.
  /// - Returns: 화면 좌우와 하단에 붙는 경로 상세 표시 객체다.
  func presentationController(
    forPresented presented: UIViewController,
    presenting: UIViewController?,
    source: UIViewController
  ) -> UIPresentationController? {
    return RouteDetailsPresentationController(
      presentedViewController: presented,
      presenting: presenting
    )
  }
}

/// 좌우 여백 없이 하단에 붙는 시트의 크기와 배경, 끌기 동작을 관리한다.
private final class RouteDetailsPresentationController: UIPresentationController {
  /// 시트 밖을 누르면 닫을 수 있는 반투명 배경이다.
  private let backdrop = UIControl()
  /// 목록을 위쪽 안전 영역까지 확장했는지 나타낸다.
  private var isExpanded = false

  /// 상단 안전 영역과 짧은 화면에서 목록에 필요한 높이를 고려한 시트 영역이다.
  override var frameOfPresentedViewInContainerView: CGRect {
    guard let container = self.containerView else { return .zero }
    /// 배경 지도가 차지하는 전체 영역이다.
    let bounds = container.bounds
    /// 확장 시 상태 표시줄 아래에 남길 위쪽 여백(포인트)이다.
    let top = container.safeAreaInsets.top + 8
    /// 홈 표시 영역을 제외한 화면의 절반을 목록과 버튼에 할당한다.
    let midpoint = (bounds.height - container.safeAreaInsets.bottom) / 2
    /// 짧은 화면에서도 목록을 읽을 수 있도록 기본 높이를 확보한다.
    let y = self.isExpanded ? top : max(top, min(midpoint, bounds.height - 360))
    return CGRect(x: 0, y: y, width: bounds.width, height: bounds.height - y)
  }

  /// 지도 위에 닫기용 배경을 넣고 시트 상단에 끌기 동작을 연결한다.
  override func presentationTransitionWillBegin() {
    guard let container = self.containerView else { return }
    self.backdrop.frame = container.bounds
    self.backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    self.backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.32)
    self.backdrop.addTarget(self, action: #selector(self.close), for: .touchUpInside)
    container.insertSubview(self.backdrop, at: 0)

    /// 목록 스크롤과 구분해 헤더에서만 시작하는 끌기 동작이다.
    let pan = UIPanGestureRecognizer(target: self, action: #selector(self.drag(_:)))
    pan.delegate = self
    self.presentedView?.addGestureRecognizer(pan)
  }

  /// 화면 회전이나 창 크기 변경 시에도 양쪽 끝을 화면에 맞춘다.
  override func containerViewWillLayoutSubviews() {
    super.containerViewWillLayoutSubviews()
    self.presentedView?.frame = self.frameOfPresentedViewInContainerView
  }

  /// 시트 상단을 누르거나 위아래로 끌었을 때 높이를 전환한다.
  func toggleHeight() {
    self.isExpanded.toggle()
    UIView.animate(withDuration: 0.25) {
      self.presentedView?.frame = self.frameOfPresentedViewInContainerView
      self.presentedView?.layoutIfNeeded()
    }
  }

  /// 위로 끌면 확장하고 아래로 끌면 기본 높이로 복귀하거나 닫는다.
  ///
  /// - Parameter gesture: 헤더에서 시작한 수직 끌기 동작이다.
  @objc private func drag(_ gesture: UIPanGestureRecognizer) {
    guard gesture.state == .ended else { return }
    /// 수직으로 움직인 거리(포인트)다.
    let offset = gesture.translation(in: self.containerView).y
    if offset > 32 {
      if self.isExpanded {
        self.toggleHeight()
      } else {
        self.close()
      }
    } else if offset < -32 && !self.isExpanded {
      self.toggleHeight()
    }
  }

  /// 아래로 끌거나 배경을 눌렀을 때 상세 화면을 닫는다.
  @objc private func close() {
    self.presentedViewController.dismiss(animated: true)
  }
}

/// 상세 목록의 스크롤과 시트 크기 변경을 구분한다.
extension RouteDetailsPresentationController: UIGestureRecognizerDelegate {
  /// 헤더에서 시작하는 수직 제스처만 시트 크기 변경에 사용한다.
  ///
  /// - Parameter gestureRecognizer: 시트에 연결한 끌기 동작이다.
  /// - Returns: 헤더를 세로로 끌기 시작했으면 참이다.
  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
    /// 시트 위에서 손가락이 이동하는 속도(포인트/초)다.
    let velocity = pan.velocity(in: self.presentedView)
    return pan.location(in: self.presentedView).y < 96 && abs(velocity.y) > abs(velocity.x)
  }
}
