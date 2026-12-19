import UIKit

/// 전체 화면 장소 검색 (S1-2). 검색어를 정해 메인 지도로 전달한다.
final class PlaceSearchViewController: UIViewController {
  // MARK: Outlets

  /// 화면 상단에서 키워드를 입력하는 검색 바다.
  @IBOutlet private weak var searchBar: UISearchBar!

  /// 키보드에 맞춰 스크롤 영역을 조정하는 스크롤 뷰.
  @IBOutlet private weak var scrollView: UIScrollView!
  /// 최근 검색어 목록.
  @IBOutlet private weak var recentTableView: UITableView!
  /// 최근 검색어 목록의 높이 제약.
  @IBOutlet private weak var recentTableHeightConstraint: NSLayoutConstraint!
  /// 최근 검색어가 없을 때 보여주는 안내.
  @IBOutlet private weak var emptyRecentView: UIView!
  /// 저장 기록이 없거나 입력과 일치하는 기록이 없을 때의 안내 문구다.
  @IBOutlet private weak var emptyRecentLabel: UILabel!
  /// 최근 검색어를 모두 지우는 버튼.
  @IBOutlet private weak var clearAllButton: UIButton!

  /// 추천 키워드 제목을 담는 영역이다.
  @IBOutlet private weak var suggestedKeywordsHeader: UIView!
  /// 추천 키워드 버튼을 담는 영역이다.
  @IBOutlet private weak var suggestedKeywordsContent: UIView!

  /// 길찾기에서만 현재 위치를 선택하는 버튼이다.
  @IBOutlet private weak var currentLocationButton: UIButton!

  // MARK: Dependencies

  /// 길찾기에서 검색할 입력란의 이름이다.
  var endpointTitle: String?
  /// 일반 검색과 분리된 길찾기 전용 전환을 담당한다.
  var endpointCoordinator: WalkingEndpointSearchCoordinator?

  /// 위치 확인 안내에서 들어와 지역만 검색하는 모드다.
  var isRegionSearch = false

  /// 최근 검색어 저장소. Coordinator가 전달한다.
  var recentSearchStore: RecentSearchStore!
  /// 입력하거나 선택한 검색어를 화면 전환 담당자에게 전달한다.
  var onSubmit: ((String) -> Void)?

  /// 왼쪽 뒤로가기 버튼을 눌렀을 때 검색 화면을 닫는다.
  var onClose: (() -> Void)?

  // MARK: State

  /// 검색어 검증과 최근 기록의 표시 상태를 관리한다.
  private lazy var viewModel = PlaceSearchViewModel(store: self.recentSearchStore)

  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.searchBar.delegate = self
    self.searchBar.text = ""
    self.searchBar.searchTextField.clearButtonMode = .whileEditing
    self.searchBar.showsCancelButton = false
    self.recentTableView.dataSource = self
    self.recentTableView.delegate = self
    self.recentTableView.backgroundColor = .clear

    self.currentLocationButton.isHidden = self.endpointCoordinator == nil
    if let title = self.endpointTitle { self.searchBar.placeholder = title }
    if self.isRegionSearch {
      self.searchBar.placeholder = "동네나 역 이름 검색"
      self.suggestedKeywordsHeader.isHidden = true
      self.suggestedKeywordsContent.isHidden = true
    } else {
      self.configureSuggestedChips()
    }
    self.renderRecentKeywords()
    self.observeKeyboard()
  }

  /// 검색 화면이 열린 뒤 바로 문자열을 입력할 수 있게 한다.
  ///
  /// - Parameter animated: 화면 표시에 애니메이션을 사용했는지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.searchBar.searchTextField.becomeFirstResponder()
  }

  /// 목록에서 검색어 입력으로 돌아왔을 때 새 검색 기록과 키보드를 복원한다.
  func resumeEndpointSearch() {
    self.viewModel.reload()
    self.renderRecentKeywords()
    self.searchBar.searchTextField.becomeFirstResponder()
  }

  /// 길찾기 검색 결과 화면에 선택 동작을 전달한다.
  ///
  /// - Parameters:
  ///   - segue: 검색 결과 화면으로 이어지는 전환이다.
  ///   - sender: 제출한 검색어다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard let results = segue.destination as? SearchResultsViewController,
      let query = sender as? String else { return }
    self.endpointCoordinator?.prepare(results, query: query)
  }

  // MARK: Actions

  /// 검색을 취소하고 지도 화면으로 돌아간다.
  ///
  /// - Parameter sender: 검색 바 왼쪽의 뒤로가기 버튼.
  @IBAction private func backDidTap(_ sender: UIButton) {
    self.onClose?()
  }

  /// 기기 위치를 현재 편집 중인 길찾기 지점으로 지정한다.
  @IBAction private func useCurrentLocation() {
    self.endpointCoordinator?.selectCurrentLocation()
  }

  /// 최근 검색어를 모두 지운다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func clearAllRecentDidTap(_ sender: UIButton) {
    self.viewModel.removeAll()
    self.renderRecentKeywords()
  }

  /// 누른 추천 키워드로 검색한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func suggestedKeywordDidTap(_ sender: UIButton) {
    self.submit(sender.currentTitle ?? "")
  }

  // MARK: Private

  /// 유효한 검색어만 전달하고 저장과 화면 전환은 기존 제출 경로에 맡긴다.
  ///
  /// - Parameter text: 검색 바, 최근 검색어 또는 추천 버튼의 문자열이다.
  private func submit(_ text: String) {
    guard !self.isBeingDismissed, let keyword = self.viewModel.keyword(for: text) else { return }
    self.onSubmit?(keyword)
  }

  /// 저장 기록과 필터 결과를 구분해 목록과 안내를 갱신한다.
  private func renderRecentKeywords() {
    /// 현재 입력과 일치하는 행이 없는지 나타낸다.
    let isEmpty = self.viewModel.keywords.isEmpty
    self.recentTableView.isHidden = isEmpty
    self.emptyRecentView.isHidden = !isEmpty
    self.emptyRecentLabel.text = self.viewModel.hasHistory
      ? "일치하는 최근 검색어가 없어요"
      : "최근 검색어가 없어요"
    self.clearAllButton.isHidden = !self.viewModel.hasHistory
    self.recentTableHeightConstraint.constant =
      self.recentTableView.rowHeight * CGFloat(self.viewModel.keywords.count)
    self.recentTableView.reloadData()
  }

  /// 추천 키워드 버튼의 글자가 길면 줄어들도록 설정한다.
  private func configureSuggestedChips() {
    for button in self.suggestedKeywordsContent.allSubviews(ofType: UIButton.self) {
      guard button.superview is UIStackView else {
        continue
      }
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.titleLabel?.minimumScaleFactor = 0.7
    }
  }

  // MARK: Keyboard

  /// 키보드 크기 변화를 구독한다.
  private func observeKeyboard() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.keyboardWillChangeFrame(_:)),
      name: UIResponder.keyboardWillChangeFrameNotification,
      object: nil
    )
  }

  /// 키보드가 가리는 만큼 스크롤 영역의 아래 여백을 늘린다.
  ///
  /// - Parameter notification: 키보드 프레임 변경 알림.
  @objc private func keyboardWillChangeFrame(_ notification: Notification) {
    guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
    else {
      return
    }
    /// 키보드가 화면을 가리는 높이.
    let overlap = max(self.view.bounds.maxY - self.view.convert(frame, from: nil).minY, 0)
    self.scrollView.contentInset.bottom = overlap
    self.scrollView.verticalScrollIndicatorInsets.bottom = overlap
  }
}

// MARK: - UISearchBarDelegate

/// 검색 바 입력을 최근 기록과 검색 제출에 연결한다.
extension PlaceSearchViewController: UISearchBarDelegate {
  /// 검색 바의 입력값으로 최근 검색어를 좁혀 표시한다.
  ///
  /// - Parameters:
  ///   - searchBar: 검색어를 입력한 검색 바.
  ///   - searchText: 현재 입력 문자열.
  func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
    self.viewModel.filter(by: searchText)
    self.renderRecentKeywords()
  }

  /// 키보드의 검색 키를 누를 때 입력값을 전달한다.
  ///
  /// - Parameter searchBar: 사용자가 편집한 검색 바.
  func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
    self.submit(searchBar.text ?? "")
  }
}

// MARK: - UITableViewDataSource

/// 최근 검색어 목록에 행을 공급한다.
extension PlaceSearchViewController: UITableViewDataSource {
  /// 최근 검색어 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 최근 검색어 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.viewModel.keywords.count
  }

  /// 최근 검색어 행에 검색어를 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 최근 검색어를 표시한 행.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: RecentSearchCell.reuseIdentifier,
      for: indexPath
    ) as? RecentSearchCell else {
      return UITableViewCell()
    }
    cell.configure(with: self.viewModel.keywords[indexPath.row])
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 최근 검색어 선택과 개별 삭제를 처리한다.
extension PlaceSearchViewController: UITableViewDelegate {
  /// 선택한 최근 검색어로 다시 검색한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.submit(self.viewModel.keywords[indexPath.row])
  }

  /// 검색어 행을 왼쪽으로 밀면 삭제 버튼을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 스와이프한 행이 속한 목록이다.
  ///   - indexPath: 삭제 버튼을 표시할 검색어의 행 위치다.
  /// - Returns: 버튼을 눌러야 해당 검색어가 삭제되는 설정이다.
  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    /// 스와이프한 행에 표시된 검색어다.
    let keyword = self.viewModel.keywords[indexPath.row]
    /// 기기에 저장된 검색어 한 개를 삭제하는 동작이다.
    let delete = UIContextualAction(style: .destructive, title: "삭제") {
      [weak self] _, _, done in
      /// 최근 검색어 목록을 갱신할 검색 화면이다.
      guard let self, self.viewModel.remove(keyword) else {
        done(false)
        return
      }

      done(true)
      self.renderRecentKeywords()
    }
    /// 전체 스와이프를 해도 버튼을 눌러야 삭제하는 설정이다.
    let configuration = UISwipeActionsConfiguration(actions: [delete])
    configuration.performsFirstActionWithFullSwipe = false

    return configuration
  }
}

// MARK: - 뷰 탐색 도우미

/// 뷰 계층에서 특정 타입의 하위 뷰를 찾는다.
private extension UIView {
  /// 모든 하위 뷰에서 지정한 타입의 뷰를 찾아 돌려준다.
  ///
  /// - Parameter type: 찾을 뷰의 타입.
  /// - Returns: 지정한 타입에 해당하는 하위 뷰 목록.
  func allSubviews<T: UIView>(ofType type: T.Type) -> [T] {
    return self.subviews.flatMap { subview -> [T] in
      /// 현재 하위 뷰 중 지정한 타입에 해당하는 뷰.
      let matches = (subview as? T).map { [$0] } ?? []
      return matches + subview.allSubviews(ofType: type)
    }
  }
}
