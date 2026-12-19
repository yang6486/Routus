import UIKit

/// 지도에 적용된 장소 목록을 표시하고 장소 선택과 추천 조건 진입을 처리하는 하단 시트다.
@MainActor
final class SearchResultsViewController: UIViewController {
  /// 결과 시트의 제목이다.
  @IBOutlet private weak var sheetTitleLabel: UILabel!
  /// 결과 시트를 닫는 버튼이다.
  @IBOutlet private weak var sheetCloseButton: UIButton!
  /// 검색 결과 장소 목록이다.
  @IBOutlet private weak var resultsTableView: UITableView!
  /// 추천 응답과 남은 시간에 따라 장소 목록 위에 표시할 안내다.
  @IBOutlet private weak var recommendationNoticeLabel: UILabel!
  /// 편도와 현장 시간만 합산한다는 안내다.
  @IBOutlet private weak var scopeLabel: UILabel!
  /// 아직 공개하지 않은 추천 개수를 표시하는 더보기 버튼이다.
  @IBOutlet private weak var moreRecommendationsButton: UIButton!
  /// 아직 공개하지 않은 장소를 요청한다.
  @IBOutlet private weak var newPlacesButton: UIButton!
  /// 이번 탐색의 제외 목록을 해제한다.
  @IBOutlet private weak var revisitButton: UIButton!
  /// 저장 장소 범위를 전체로 전환한다.
  @IBOutlet private weak var allPlacesButton: UIButton!
  /// 도보 미완료 또는 실패한 검색을 다시 요청한다.
  @IBOutlet private weak var retryButton: UIButton!
  /// 일반 검색 결과에서 분리되더라도 보관할 추천 목록 하단 뷰다.
  @IBOutlet private var moreRecommendationsFooter: UIView!

  /// AI 추천 결과에서 적용한 조건을 다시 편집하는 버튼이다.
  @IBOutlet private weak var sheetConditionsButton: UIButton!

  /// 길찾기에서 전달한 검색어다.
  var endpointQuery: String?
  /// 메인 지도 검색과 독립된 장소 조회 동작이다.
  var loadEndpoints: (() async throws -> [Place])?
  /// 장소 상세 대신 선택한 경로 지점을 전달한다.
  var onEndpoint: ((Place) -> Void)?
  /// 검색어 입력으로 복귀할 때 사용할 동작이다.
  var closeEndpoints: (() -> Void)?
  /// 목록을 닫을 때 취소할 조회 작업이다.
  private var endpointTask: Task<Void, Never>?

  /// 지도와 공유하는 검색 상태다.
  var viewModel: MainMapViewModel!
  /// 시트 전환과 장소 선택을 처리한다.
  weak var coordinator: MainMapCoordinator?

  /// 지도가 같은 묶음을 다시 열 때 전달할 펼침과 공개 및 숨김 상태다.
  var recommendationPage: RecommendationResultsPage?
  /// 목록 변경 시 지도와 상세 비교에 사용할 동일한 후보를 전달한다.
  var onPageChange: ((RecommendationResultsPage) -> Void)?
  /// 지도에서 구분한 입력 오류와 장소 정보 오류를 전달받는다.
  var failureOutcome: RecommendationResultNotice.Outcome = .networkFailure

  /// 지도에 이미 전달한 상태를 중복 보고하지 않도록 보관한다.
  private var reportedPage: RecommendationResultsPage?
  /// 다음 만료 경계에서 목록을 다시 검사할 작업이다.
  private var refreshTask: Task<Void, Never>?

  /// 결과 목록에 현재 표시 중인 장소.
  private var renderedPlaces: [Place] = []
  /// 각 결과 행의 저장 상태를 표시하는 데 사용할 즐겨찾기 목록이다.
  private var savedFavorites: [FavoritePlace] = []
  /// 장소의 즐겨찾기 저장과 취소 결과를 잠시 표시한다.
  private let favoriteToast = FavoriteToast()
  /// 목록에 선택 표시를 한 장소 ID.
  private var renderedSelectedPlaceID: String?
  /// 현재 행을 구성할 때 사용한 검색 모드다.
  private var renderedResultMode: PlaceSearchMode?
  /// 시트가 표시되어 실제 스크롤을 저장할 수 있는지 나타낸다.
  private var recordsScrollOffset = false
  /// 스크롤 위치를 복원하는 중인지 여부.
  private var isRestoringScrollOffset = false

  /// 스토리보드의 목록을 설정하고 현재 결과를 표시한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureTableView()
    if let query = self.endpointQuery {
      self.sheetTitleLabel.text = query
      self.sheetCloseButton.accessibilityHint = "검색어 입력으로 돌아갑니다"
      self.resultsTableView.tableFooterView = nil
      self.loadEndpointRows()
      return
    }
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.appDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
    self.savedFavorites = (try? self.coordinator?.loadFavorites()) ?? []
    self.renderResults()
  }

  /// 실제 시트 크기에 맞춰 목록 스크롤을 복원한다.
  ///
  /// - Parameter animated: 나타날 때 애니메이션을 사용할지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard self.endpointQuery == nil else { return }
    self.renderResults()
    self.restoreScrollOffset()
    self.recordsScrollOffset = true
  }

  /// 시트를 닫는 동안 일어나는 레이아웃 변경으로 스크롤 위치를 덮어쓰지 않는다.
  ///
  /// - Parameter animated: 화면을 닫을 때 애니메이션을 사용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.refreshTask?.cancel()
    self.endpointTask?.cancel()
    self.recordsScrollOffset = false
  }

  /// 결과 목록을 닫는다.
  ///
  /// - Parameter sender: 닫기 버튼.
  @IBAction private func closeDidTap(_ sender: UIButton) {
    if let close = self.closeEndpoints {
      close()
      return
    }
    self.coordinator?.closeSearchResults()
  }

  /// 현재 추천 조건을 편집한다.
  ///
  /// - Parameter sender: 조건 수정 버튼.
  @IBAction private func conditionsDidTap(_ sender: UIButton) {
    if self.endpointQuery != nil {
      self.loadEndpointRows()
      return
    }
    self.coordinator?.openRecommendationConditions()
  }

  /// 현재 목록의 위치를 유지한 채 남은 추천을 한 번에 펼친다.
  ///
  /// - Parameter sender: 더보기 버튼이다.
  @IBAction private func moreRecommendationsDidTap(_ sender: UIButton) {
    /// 기존 지도 모델에서 펼칠 때 초기화하는 스크롤 위치다.
    let offset = self.resultsTableView.contentOffset.y
    self.recommendationPage?.expand()
    self.viewModel.showMoreRecommendations()
    self.renderResults()
    self.viewModel.resultsScrollOffset = Double(offset)
    self.restoreScrollOffset()
  }

  // MARK: - 길찾기 지점 선택

  /// 추천 버튼 자리에 진행 상태와 재시도를 표시하고 선택 가능한 장소를 불러온다.
  private func loadEndpointRows() {
    guard let load = self.loadEndpoints else { return }
    self.recommendationNoticeLabel.isHidden = true
    self.sheetConditionsButton.isEnabled = false
    self.sheetConditionsButton.setTitle("검색 중…", for: .normal)
    self.endpointTask?.cancel()
    self.endpointTask = Task { [weak self] in
      do {
        /// 서버에서 받은 순서 그대로 표시할 장소다.
        let places = try await load()
        guard let self, !Task.isCancelled else { return }
        self.renderedPlaces = places
        self.resultsTableView.reloadData()
        /// 검색 결과 유무와 선택 방법을 알리는 문구다.
        let title = places.isEmpty ? "검색 결과가 없어요" : "장소 선택 · \(places.count)곳"
        self.sheetConditionsButton.setTitle(title, for: .normal)
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.sheetConditionsButton.isEnabled = true
        self.sheetConditionsButton.setTitle("다시 시도", for: .normal)
        self.recommendationNoticeLabel.isHidden = false
        self.recommendationNoticeLabel.text = (error as? ServiceError)?.userMessage
          ?? "장소를 검색하지 못했어요."
      }
    }
  }

  // MARK: - 검색 결과 목록

  /// 검색 결과 목록의 데이터 소스와 모양을 설정한다.
  private func configureTableView() {
    self.resultsTableView.dataSource = self
    self.resultsTableView.delegate = self
    self.resultsTableView.rowHeight = UITableView.automaticDimension
    self.resultsTableView.estimatedRowHeight = 88
    self.resultsTableView.contentInset.bottom = 12
  }

  /// 결과 목록과 시트의 표시 상태를 갱신한다.
  func renderResults() {
    guard self.isViewLoaded else { return }

    /// 표시할 결과 장소 목록.
    let recommendations = self.refreshRecommendations(at: Date())
    /// 지도에서 제공한 일반 검색 또는 현재 유효한 추천 목록이다.
    let places = recommendations ?? self.viewModel.places
    /// 선택된 장소 ID.
    let selectedID = self.viewModel.selectedPlaceID

    /// 행의 상세 종류와 저장 동작에 사용할 결과 모드다.
    let mode = self.viewModel.resultMode
    if places != self.renderedPlaces || mode != self.renderedResultMode {
      self.renderedPlaces = places
      self.renderedResultMode = mode
      self.renderedSelectedPlaceID = selectedID
      self.reloadResultRows()
    } else if selectedID != self.renderedSelectedPlaceID {
      self.updateSelection(from: self.renderedSelectedPlaceID, to: selectedID)
      self.renderedSelectedPlaceID = selectedID
    }

    self.sheetTitleLabel.text = self.viewModel.resultsTitle
    guard recommendations == nil else { return }
    self.recommendationNoticeLabel.isHidden = !self.viewModel.isShowingRecommendationFallback
    self.scopeLabel.isHidden = !self.viewModel.showsRecommendationPages
    self.renderMoreRecommendations()
    self.sheetConditionsButton.isHidden = mode != .conditions
  }

  /// 지도 모델이 보관한 전체 응답에서 현재 공개된 장소를 제외한 개수를 표시한다.
  private func renderMoreRecommendations() {
    guard self.viewModel.canShowMoreRecommendations else {
      self.resultsTableView.tableFooterView = nil
      return
    }
    /// 재시도 중 이전 결과를 보여줄 때에도 해당 목록의 개수를 사용한다.
    let candidates: [Place]
    switch self.viewModel.searchState {
    case let .results(_, response):
      candidates = response.places
    case let .failed(_, previous?, _):
      candidates = previous
    default:
      self.resultsTableView.tableFooterView = nil
      return
    }
    /// 한 묶음의 최대 표시 수를 반영한 더보기 개수다.
    let remaining = min(candidates.count, RecommendationResultsPage.maximumCount)
      - self.renderedPlaces.count
    self.moreRecommendationsButton.configuration?.title = "더보기 \(remaining)개"
    guard self.resultsTableView.tableFooterView !== self.moreRecommendationsFooter else { return }
    self.updateFooter()
  }

  // MARK: - 추천 목록 갱신

  /// 지도에서 전달한 검색 결과를 현재 출발 시각에 맞춰 갱신한다.
  ///
  /// - Parameter now: 남은 시간과 활동 가능 여부를 함께 확인할 기준 시각이다.
  /// - Returns: 표시할 추천 장소이며 일반 검색 또는 이전 형식이면 nil이다.
  private func refreshRecommendations(at now: Date) -> [Place]? {
    guard let input = self.viewModel.currentActivitySearch,
      case let .conditions(_, _, _, preferences?) = self.viewModel.lastRequest else {
      return nil
    }

    /// 이번 응답에서 유효한 목록과 별개로 표시할 상태다.
    let outcome: RecommendationResultNotice.Outcome
    /// 지도에서 보관하는 현재 응답의 후보들이다.
    let candidates: [Place]
    switch self.viewModel.searchState {
    case let .results(.conditions, response):
      guard self.viewModel.showsRecommendationPages else { return nil }
      candidates = response.places
      outcome = .success(
        incomplete: response.walkingEvaluationIncomplete,
        fallback: response.recommendationUnavailable
      )
    case .empty(.conditions):
      candidates = []
      outcome = .success(incomplete: false, fallback: false)
    case .walkingEvaluationIncomplete:
      candidates = []
      outcome = .success(incomplete: true, fallback: false)
    case let .failed(_, previous, walkingFailure):
      guard previous == nil || self.viewModel.resultMode == .conditions else { return nil }
      candidates = previous ?? []
      outcome = walkingFailure ? .walkingFailure : self.failureOutcome
    default:
      return nil
    }

    if self.recommendationPage == nil {
      self.recommendationPage = RecommendationResultsPage(
        places: candidates,
        deadline: input.deadline,
        departureAt: now,
        isExpanded: self.viewModel.places.count > 3
      )
    }
    guard var page = self.recommendationPage else { return nil }
    page.removeExpiredPlaces(departureAt: now, deadline: input.deadline)
    page.recordExposure()
    self.recommendationPage = page
    if self.reportedPage != page {
      self.reportedPage = page
      self.onPageChange?(page)
    }

    /// 마감과 실패 여부에 따라 허용된 동작만 제공한다.
    let notice = RecommendationResultNotice(
      outcome: outcome,
      page: page,
      remaining: input.deadline.timeIntervalSince(now),
      hasExclusions: preferences.excludedPlaceIDs?.isEmpty == false,
      savedOnly: input.includedIDs != nil
    )
    self.renderNotice(notice, page: page)
    self.scheduleRefresh(for: page, deadline: input.deadline, now: now)
    return notice.requiresNewTime ? [] : page.visiblePlaces
  }

  /// 마지막 출발 가능 시각과 제자리 안내 경계가 지난 직후에만 다시 검사한다.
  ///
  /// - Parameters:
  ///   - page: 현재 표시할 추천 묶음이다.
  ///   - deadline: 최초 요청의 마감 시각이다.
  ///   - now: 이번 판정에 사용한 시각이다.
  private func scheduleRefresh(for page: RecommendationResultsPage, deadline: Date, now: Date) {
    self.refreshTask?.cancel()
    guard deadline > now, self.view.window != nil else { return }
    /// 현재 후보가 만료되거나 제자리 안내가 사라지는 시각이다.
    var limit = page.nextDepartureLimit(deadline: deadline)
    /// 7분이 남은 시점까지 제자리 활동을 제공한다.
    let ideaLimit = deadline.addingTimeInterval(-420)
    if page.eligiblePlaces.isEmpty && ideaLimit >= now { limit = ideaLimit }
    self.refreshTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(max(0, limit.timeIntervalSinceNow) + 0.05))
      guard !Task.isCancelled else { return }
      self?.renderResults()
    }
  }

  /// 앱이 다시 활성화되면 백그라운드에서 지난 시간을 반영한다.
  @objc private func appDidBecomeActive() {
    guard self.viewIfLoaded?.window != nil, self.recommendationPage != nil else { return }
    self.renderResults()
  }

  /// 스토리보드의 안내와 버튼을 현재 추천 상태에 맞춰 표시한다.
  ///
  /// - Parameters:
  ///   - notice: 응답과 남은 시간으로 판단한 행동과 안내다.
  ///   - page: 더보기 개수와 후보 목록을 제공하는 묶음이다.
  private func renderNotice(
    _ notice: RecommendationResultNotice,
    page: RecommendationResultsPage
  ) {
    self.recommendationNoticeLabel.text = notice.message
    self.recommendationNoticeLabel.isHidden = notice.message == nil
    self.scopeLabel.isHidden = page.eligiblePlaces.isEmpty || notice.requiresNewTime
    self.sheetConditionsButton.isHidden = false
    self.sheetConditionsButton.setTitle(
      notice.requiresNewTime ? "시간 다시 설정" : "조건 수정",
      for: .normal
    )
    self.newPlacesButton.isHidden = !notice.canRequestNew
    self.revisitButton.isHidden = !notice.canRevisit
    self.allPlacesButton.isHidden = !notice.canSearchAll
    self.retryButton.isHidden = !notice.canRetry
    self.moreRecommendationsButton.isHidden = !page.canExpand || notice.requiresNewTime
    self.moreRecommendationsButton.configuration?.title = "더보기 \(page.remainingCount)개"
    self.updateFooter()
  }

  /// 표시할 동작에 맞춰 스토리보드의 하단 영역 높이를 적용한다.
  private func updateFooter() {
    /// 현재 목록에서 선택 가능한 버튼들이다.
    let actions = [
      self.moreRecommendationsButton, self.newPlacesButton, self.revisitButton,
      self.allPlacesButton, self.retryButton,
    ]
    guard actions.contains(where: { $0?.isHidden == false }) else {
      self.resultsTableView.tableFooterView = nil
      return
    }
    /// 글자 크기와 표시 중인 버튼을 반영한 하단 영역의 실제 크기다.
    let size = self.moreRecommendationsFooter.systemLayoutSizeFitting(
      CGSize(width: self.resultsTableView.bounds.width, height: 0),
      withHorizontalFittingPriority: .required,
      verticalFittingPriority: .fittingSizeLevel
    )
    if self.resultsTableView.tableFooterView == nil
      || self.moreRecommendationsFooter.frame.size != size {
      self.moreRecommendationsFooter.frame.size = size
      self.resultsTableView.tableFooterView = self.moreRecommendationsFooter
    }
  }

  /// 선택한 장소를 이번 묶음에서 빼고 기기 설정에 맞춰 관심 없음 신호를 전달한다.
  ///
  /// - Parameter place: 숨기려는 추천 장소다.
  private func hidePlace(_ place: Place) {
    guard self.recommendationPage?.visiblePlaceIDs.contains(place.id) == true else { return }
    self.recommendationPage?.hide(placeID: place.id)
    self.renderResults()
    do {
      try FileActivityStore.shared.get().dismissRecommendation(place)
    } catch {
      self.recommendationNoticeLabel.text = "장소를 숨겼지만 취향 기록을 저장하지 못했어요."
      self.recommendationNoticeLabel.isHidden = false
    }
  }

  // MARK: - 추천 요청

  /// 공개했거나 숨긴 장소를 제외한 다음 묶음을 요청한다.
  ///
  /// - Parameter sender: 새로운 곳 추천 버튼이다.
  @IBAction private func newPlacesDidTap(_ sender: UIButton) {
    guard case let .conditions(_, _, _, preferences?) = self.viewModel.lastRequest,
      let page = self.recommendationPage else { return }
    /// 이전 묶음과 이번에 본 장소를 합친 제외 목록이다.
    let excluded = page.exclusions(addingTo: preferences.excludedPlaceIDs ?? [])
    self.requestRecommendations(excluding: excluded)
  }

  /// 마감과 저장 범위를 유지하고 이번 탐색의 제외 목록을 비운다.
  ///
  /// - Parameter sender: 이전에 본 곳 다시 보기 버튼이다.
  @IBAction private func revisitDidTap(_ sender: UIButton) {
    self.requestRecommendations(excluding: [])
  }

  /// 저장 장소 제한과 이번 탐색의 제외 목록을 함께 해제한다.
  ///
  /// - Parameter sender: 전체 장소에서 찾기 버튼이다.
  @IBAction private func allPlacesDidTap(_ sender: UIButton) {
    self.requestRecommendations(excluding: [], searchAll: true)
  }

  /// 실패하거나 검사를 마치지 못한 검색을 같은 조건으로 다시 요청한다.
  ///
  /// - Parameter sender: 다시 시도 버튼이다.
  @IBAction private func retryDidTap(_ sender: UIButton) {
    guard case let .conditions(_, _, _, preferences?) = self.viewModel.lastRequest else { return }
    self.requestRecommendations(excluding: preferences.excludedPlaceIDs ?? [])
  }

  /// 현재 기준 좌표와 마감을 보존해 지도 모델에 추천 요청을 전달한다.
  ///
  /// - Parameters:
  ///   - excludedIDs: 이번 요청에서 제외할 장소 ID다.
  ///   - searchAll: 저장 장소 범위까지 해제할지 나타낸다.
  private func requestRecommendations(excluding excludedIDs: [String], searchAll: Bool = false) {
    guard let current = self.viewModel.currentActivitySearch,
      let center = self.viewModel.lastRequest?.center else { return }
    if case .loading = self.viewModel.searchState { return }
    guard current.deadline > Date() else {
      self.renderResults()
      return
    }
    /// 기존 입력에서 요청 범위만 반영한 값이다.
    let input = ActivitySearchInput(
      criteria: current.criteria,
      deadline: current.deadline,
      includedIDs: searchAll ? nil : current.includedIDs
    )
    self.refreshTask?.cancel()
    self.viewModel.submitActivitySearch(input, center: center, excludedIDs: excludedIDs)
  }

  /// 선택된 장소가 바뀌면 행 표시를 바꾸고 해당 행으로 스크롤한다.
  ///
  /// - Parameters:
  ///   - oldID: 이전에 선택돼 있던 장소 ID. 없으면 nil이다.
  ///   - newID: 새로 선택된 장소 ID. 없으면 nil이다.
  private func updateSelection(from oldID: String?, to newID: String?) {
    /// 선택 상태가 바뀐 장소 ID 목록.
    let changedIDs = [oldID, newID].compactMap { $0 }
    /// 선택 표시를 바꿀 행의 위치 목록.
    let indexPaths = changedIDs.compactMap { id in
      self.renderedPlaces.firstIndex { $0.id == id }.map { IndexPath(row: $0, section: 0) }
    }
    for indexPath in indexPaths {
      guard let cell = self.resultsTableView.cellForRow(at: indexPath) as? PlaceResultCell else {
        continue
      }
      cell.setMarkerSelected(self.renderedPlaces[indexPath.row].id == newID)
    }
    // 지도에서 마커를 선택하면 같은 장소 행으로 목록을 이동한다.
    if let newID, let row = self.renderedPlaces.firstIndex(where: { $0.id == newID }),
      self.resultsTableView.cellForRow(at: IndexPath(row: row, section: 0)) == nil {
      self.resultsTableView.scrollToRow(
        at: IndexPath(row: row, section: 0),
        at: .middle,
        animated: true
      )
    }
  }

  /// 목록이 새로 배치되는 동안 보관한 스크롤 위치를 덮어쓰지 않고 행을 갱신한다.
  private func reloadResultRows() {
    self.isRestoringScrollOffset = true
    self.resultsTableView.reloadData()
    self.isRestoringScrollOffset = false
    self.restoreScrollOffset()
  }

  /// 선택한 장소의 즐겨찾기 상태를 바꾸고 결과를 안내한다.
  ///
  /// - Parameter place: 즐겨찾기에 추가하거나 삭제할 장소.
  private func toggleFavorite(_ place: Place) {
    do {
      guard let saved = try self.coordinator?.toggleFavorite(place) else { return }
      self.savedFavorites.removeAll { $0.place.id == place.id }
      if saved {
        /// 목록을 다시 스크롤할 때 사용할 저장 항목이다.
        let favorite = FavoritePlace(place: place, recommendation: place.recommendation)
        self.savedFavorites.append(favorite)
      }

      // 목록을 다시 배치하면 자동으로 계산한 행 높이가 달라져 스크롤이 움직인다.
      for indexPath in self.resultsTableView.indexPathsForVisibleRows ?? [] {
        /// 같은 장소를 표시하는 행의 저장 상태만 갱신한다.
        let candidate = self.renderedPlaces[indexPath.row]
        guard candidate.id == place.id else { continue }
        /// 현재 화면에 표시된 장소 행이다.
        let cell = self.resultsTableView.cellForRow(at: indexPath) as? PlaceResultCell
        cell?.showFavorite(isSaved: self.savedFavorites.contains { $0.includes(candidate) })
      }
      self.favoriteToast.show(saved: saved, in: self.view)
    } catch {
      /// 저장소에서 변경에 실패했을 때 표시하는 안내다.
      let alert = UIAlertController(
        title: "즐겨찾기를 변경하지 못했어요",
        message: nil,
        preferredStyle: .alert
      )
      alert.addAction(UIAlertAction(title: "확인", style: .default))
      self.present(alert, animated: true)
    }
  }

  /// 결과 목록의 스크롤 위치를 ViewModel에 보관한 값으로 되돌린다.
  private func restoreScrollOffset() {
    guard self.resultsTableView.window != nil else { return }
    self.isRestoringScrollOffset = true
    defer { self.isRestoringScrollOffset = false }
    self.resultsTableView.layoutIfNeeded()
    /// 복원할 스크롤 위치.
    let offset = CGPoint(x: 0, y: self.viewModel.resultsScrollOffset)
    /// 스크롤할 수 있는 최대 위치.
    let maxOffset = max(
      self.resultsTableView.contentSize.height - self.resultsTableView.bounds.height
        + self.resultsTableView.adjustedContentInset.bottom,
      -self.resultsTableView.adjustedContentInset.top
    )
    /// 목록 상단까지 내릴 수 있는 최소 스크롤 위치다.
    let minOffset = -self.resultsTableView.adjustedContentInset.top
    self.resultsTableView.setContentOffset(
      CGPoint(x: 0, y: max(minOffset, min(offset.y, maxOffset))),
      animated: false
    )
  }
}

// MARK: - UITableViewDataSource

/// 결과 시트 목록에 장소 행을 공급한다.
extension SearchResultsViewController: UITableViewDataSource {
  /// 결과 목록의 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 장소 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.renderedPlaces.count
  }

  /// 결과 목록의 행에 장소를 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 장소를 표시한 행.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: PlaceResultCell.reuseIdentifier,
      for: indexPath
    ) as? PlaceResultCell else {
      return UITableViewCell()
    }
    /// 행에 표시할 장소.
    let place = self.renderedPlaces[indexPath.row]
    if self.endpointQuery != nil {
      cell.configure(
        with: place,
        isSelected: false,
        isSaved: false,
        onFavorite: nil
      )
      cell.accessoryType = .disclosureIndicator
      cell.accessibilityHint = "길찾기 지점으로 선택합니다"
      return cell
    }
    cell.configure(
      with: place,
      number: self.viewModel.showsRecommendationPages ? indexPath.row + 1 : nil,
      context: self.viewModel.recommendationContext(for: place),
      isSelected: place.id == self.viewModel.selectedPlaceID,
      isSaved: self.savedFavorites.contains { $0.includes(place) },
      onHidePlace: self.recommendationPage == nil ? nil : { [weak self] in
        self?.hidePlace(place)
      },
      onFavorite: { [weak self] in self?.toggleFavorite(place) }
    )
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 결과 시트 목록의 선택과 스크롤 이벤트를 처리한다.
extension SearchResultsViewController: UITableViewDelegate {
  /// 선택한 장소의 상세 화면을 연다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    if let select = self.onEndpoint {
      select(self.renderedPlaces[indexPath.row])
      return
    }
    /// 상세에서 복귀할 때 같은 장소를 선택할 수 있도록 지도에 전달한다.
    let place = self.renderedPlaces[indexPath.row]
    if self.recommendationPage != nil {
      self.renderResults()
      guard self.renderedPlaces.contains(where: { $0.id == place.id }) else { return }
    }
    self.viewModel.selectPlace(id: place.id)
    self.coordinator?.openPlace(
      place,
      mode: self.viewModel.resultMode ?? .keyword
    )
  }

  /// 결과 목록의 스크롤 위치를 ViewModel에 보관한다.
  ///
  /// - Parameter scrollView: 스크롤이 일어난 스크롤 뷰.
  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard scrollView === self.resultsTableView, self.recordsScrollOffset,
      self.viewModel.isResultsSheetVisible,
      !self.isRestoringScrollOffset, !self.viewModel.isRouteActive else {
      return
    }
    self.viewModel.resultsScrollOffset = Double(scrollView.contentOffset.y)
  }
}
