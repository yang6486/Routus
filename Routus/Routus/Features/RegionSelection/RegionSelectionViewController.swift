import UIKit

/// 장소 검색 화면에서 조회한 후보 중 검색 기준 지역을 선택하는 시트다.
final class RegionSelectionViewController: UIViewController {
  /// 지역 검색 입력을 처리하는 데 쓰는 상수다.
  private enum Metric {
    /// 손잡이 드래그로 높이를 변경하는 이동 기준(포인트).
    static let dragThreshold: CGFloat = 36
    /// 시트 높이 전환 시간(초).
    static let resizeDuration: TimeInterval = 0.25
  }

  // MARK: Outlets

  /// 지역 검색 결과 목록이다.
  @IBOutlet private weak var resultsTableView: UITableView!
  /// 후보가 없거나 조회에 실패했을 때 표시하는 안내 문구다.
  @IBOutlet private weak var messageLabel: UILabel!

  /// 화면 하단에 맞닿는 지역 선택 영역이다.
  @IBOutlet private weak var sheetView: UIView!
  /// 중간 높이와 큰 높이를 적용하는 시트 높이 제약이다.
  @IBOutlet private weak var sheetHeightConstraint: NSLayoutConstraint!
  /// 시트 높이를 바꾸는 터치·드래그 영역이다.
  @IBOutlet private weak var sheetHandleButton: UIButton!

  // MARK: Dependencies

  /// 장소 검색 화면에서 조회한 지역 후보다.
  var regions: [SearchRegion] = []
  /// 지역 조회에 실패한 경우 표시할 메시지다.
  var errorMessage: String?
  /// 지역을 골랐을 때 호출하는 동작.
  var onSelect: ((SearchRegion) -> Void)?
  /// 시트를 닫을 때 호출하는 동작.
  var onClose: (() -> Void)?

  // MARK: State

  /// 시트가 큰 높이로 펼쳐졌는지 나타낸다.
  private var isSheetExpanded = false
  /// 화면 크기가 바뀌었는지 확인할 직전 레이아웃의 최대 시트 높이다.
  private var lastMaximumSheetHeight: CGFloat?

  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureSheet()

    self.resultsTableView.dataSource = self
    self.resultsTableView.delegate = self
    self.resultsTableView.rowHeight = UITableView.automaticDimension
    self.resultsTableView.estimatedRowHeight = 64
    self.messageLabel.isHidden = !self.regions.isEmpty
    self.messageLabel.text = self.errorMessage ?? "지역을 찾지 못했어요. 다른 이름으로 검색해 보세요."
  }

  /// 화면 회전이나 안전 영역 변화에 맞춰 현재 단계의 시트 높이를 다시 계산한다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    /// 현재 화면에서 시트를 펼칠 수 있는 최대 높이다.
    let maximum = self.maximumSheetHeight
    guard self.lastMaximumSheetHeight != maximum else { return }

    self.lastMaximumSheetHeight = maximum
    self.sheetHeightConstraint.constant = self.sheetHeight(expanded: self.isSheetExpanded)
  }

  // MARK: Sheet

  /// 시트의 위쪽 모서리와 손잡이를 설정한다.
  private func configureSheet() {
    self.view.accessibilityViewIsModal = true
    self.sheetHandleButton.accessibilityValue = "중간 높이"
    self.sheetView.layer.cornerRadius = BottomSheetTransition.cornerRadius
    self.sheetView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    self.sheetHandleButton.addGestureRecognizer(
      UIPanGestureRecognizer(target: self, action: #selector(self.dragSheetHandle(_:)))
    )
  }

  /// 상태 표시줄 아래부터 화면 맨 아래까지 사용할 수 있는 높이다.
  private var maximumSheetHeight: CGFloat {
    return max(0, self.view.bounds.height - self.view.safeAreaInsets.top - 12)
  }

  /// 현재 화면 크기에서 시트의 열림 단계에 맞는 높이를 계산한다.
  ///
  /// - Parameter expanded: 큰 높이로 펼칠지 여부다.
  /// - Returns: 화면 하단에서부터 계산한 시트 높이(포인트)다.
  private func sheetHeight(expanded: Bool) -> CGFloat {
    /// 현재 화면에서 사용할 수 있는 최대 시트 높이다.
    let maximum = self.maximumSheetHeight
    return expanded ? maximum : min(maximum, max(260, maximum * 0.52))
  }

  /// 시트를 지정한 높이로 움직인다.
  ///
  /// - Parameter expanded: 큰 높이로 펼칠지 여부다.
  private func setSheetExpanded(_ expanded: Bool) {
    self.isSheetExpanded = expanded
    self.sheetHandleButton.accessibilityValue = expanded ? "큰 높이" : "중간 높이"
    self.sheetHeightConstraint.constant = self.sheetHeight(expanded: expanded)
    UIView.animate(withDuration: Metric.resizeDuration) {
      self.view.layoutIfNeeded()
    }
  }

  /// 손잡이를 탭하면 중간 높이와 큰 높이 사이를 전환한다.
  ///
  /// - Parameter sender: 시트 높이 전환 버튼이다.
  @IBAction private func toggleSheetHeight(_ sender: UIButton) {
    self.setSheetExpanded(!self.isSheetExpanded)
  }

  /// 손잡이 드래그에 맞춰 시트의 높이를 조정한다.
  ///
  /// - Parameter gesture: 손잡이의 세로 이동을 전달하는 제스처다.
  @objc private func dragSheetHandle(_ gesture: UIPanGestureRecognizer) {
    /// 손잡이를 누른 뒤 아래 방향으로 이동한 거리(포인트)다.
    let offset = gesture.translation(in: self.view).y
    switch gesture.state {
    case .changed:
      /// 드래그가 시작되기 전 시트 높이다.
      let current = self.sheetHeight(expanded: self.isSheetExpanded)
      self.sheetHeightConstraint.constant = min(
        self.maximumSheetHeight,
        max(min(180, self.maximumSheetHeight), current - offset)
      )
      self.view.layoutIfNeeded()
    case .ended:
      if offset < -Metric.dragThreshold {
        self.setSheetExpanded(true)
      } else if offset > Metric.dragThreshold, !self.isSheetExpanded {
        self.finish(with: nil)
      } else {
        self.setSheetExpanded(offset > Metric.dragThreshold ? false : self.isSheetExpanded)
      }
    case .cancelled, .failed:
      self.setSheetExpanded(self.isSheetExpanded)
    default:
      break
    }
  }

  // MARK: Actions

  /// 중복 탭이나 닫기 동작이 겹쳐도 첫 선택 또는 취소만 전달한다.
  ///
  /// - Parameter region: 시트가 닫힌 뒤 지도에 적용할 지역이며 취소하면 nil이다.
  private func finish(with region: SearchRegion?) {
    guard !self.isBeingPresented, !self.isBeingDismissed else { return }
    /// 화면 전환을 시작하기 전에 완료 동작을 한 번만 꺼낸다.
    let select = self.onSelect
    /// 취소할 때는 기존 탐색 상태를 그대로 유지한다.
    let close = self.onClose
    self.onSelect = nil
    self.onClose = nil

    if let region {
      select?(region)
    } else {
      close?()
    }
  }

  /// 지역 선택 시트를 닫는다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func closeButtonDidTap(_ sender: UIButton) {
    self.finish(with: nil)
  }
}

// MARK: - UITableViewDataSource

/// 지역 검색 결과 목록에 행을 공급한다.
extension RegionSelectionViewController: UITableViewDataSource {
  /// 지역 검색 결과 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 지역 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.regions.count
  }

  /// 지역 검색 결과 행에 지역을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 지역을 표시한 행.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: RegionCell.reuseIdentifier,
      for: indexPath
    ) as? RegionCell else {
      return UITableViewCell()
    }
    cell.configure(with: self.regions[indexPath.row])
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 지역 검색 결과 선택을 처리한다.
extension RegionSelectionViewController: UITableViewDelegate {
  /// 선택한 지역을 검색 기준 지역으로 전달한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.finish(with: self.regions[indexPath.row])
  }
}
