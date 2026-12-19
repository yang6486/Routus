import Foundation

/// 추천 한 묶음에서 지도와 목록에 함께 공개할 장소를 서버 순서대로 관리한다.
nonisolated struct RecommendationResultsPage: Equatable, Sendable {
  /// 대표 활동 한 개와 대안 두 개를 먼저 보여준다.
  private static let initialCount = 3
  /// 한 묶음에서 공개할 수 있는 최대 장소 수다.
  static let maximumCount = 10

  /// 아직 펼치지 않은 절약 대안까지 포함한 유효 후보 목록이다.
  private(set) var eligiblePlaces: [Place] = []
  /// 이 묶음에서 실제로 공개한 장소이며 이후 만료된 장소도 포함한다.
  private(set) var seenPlaceIDs: Set<String> = []
  /// 이번 묶음에서 사용자가 관심 없음을 선택한 장소 ID다.
  private(set) var hiddenPlaceIDs: Set<String> = []
  /// 시간 조건을 벗어나 목록과 상세 비교에서 제외한 장소 ID다.
  private(set) var expiredPlaceIDs: Set<String> = []
  /// 더보기로 현재 묶음을 펼쳤는지 나타낸다.
  private(set) var isExpanded = false

  /// 현재 지도와 목록에 같은 번호로 표시할 장소다.
  var visiblePlaces: [Place] {
    self.places(in: self.eligiblePlaces)
  }
  /// 지도에서 공개 이력을 누적할 수 있도록 현재 표시 순서대로 제공하는 ID다.
  var visiblePlaceIDs: [String] {
    self.visiblePlaces.map(\.id)
  }
  /// 더보기를 누르면 추가로 공개할 장소 수다.
  var remainingCount: Int {
    self.eligiblePlaces.count - self.visiblePlaces.count
  }
  /// 현재 묶음에서 한 번 더 펼칠 수 있는지 나타낸다.
  var canExpand: Bool {
    self.canAdvance(count: self.eligiblePlaces.count)
  }

  /// 기존 지도와 미리보기에서 사용할 빈 목록을 만든다.
  init() {}

  /// 검색 응답을 받거나 탐색 상태를 복원할 때 유효한 추천 목록을 만든다.
  ///
  /// - Parameters:
  ///   - places: 서버가 정한 순서의 추천 장소다.
  ///   - deadline: 조건을 제출할 때 정한 마감 시각이다.
  ///   - departureAt: 목록의 모든 후보에 공통으로 적용할 출발 시각이다.
  ///   - hiddenPlaceIDs: 현재 탐색에서 이미 숨긴 장소 ID다.
  ///   - isExpanded: 복원할 묶음이 펼쳐져 있었는지 나타낸다.
  init(
    places: [Place],
    deadline: Date,
    departureAt: Date,
    hiddenPlaceIDs: Set<String> = [],
    isExpanded: Bool = false
  ) {
    self.hiddenPlaceIDs = hiddenPlaceIDs
    self.isExpanded = isExpanded
    self.eligiblePlaces = places.prefix(Self.maximumCount).filter {
      !hiddenPlaceIDs.contains($0.id)
    }
    self.removeExpiredPlaces(departureAt: departureAt, deadline: deadline)
  }

  /// 상세 복귀나 앱 재활성화 시 같은 마감으로 입장과 종료 가능 여부를 다시 확인한다.
  ///
  /// - Parameters:
  ///   - departureAt: 다시 확인하는 시점의 출발 시각이다.
  ///   - deadline: 처음 조건을 제출했을 때 정한 마감 시각이다.
  mutating func removeExpiredPlaces(departureAt: Date, deadline: Date) {
    /// 이번 검사에서 시간 조건을 벗어난 장소를 모은다.
    var expiredIDs = Set<String>()
    self.eligiblePlaces.removeAll { place in
      guard let activity = place.recommendation,
        let walkingSeconds = activity.walkingDurationSeconds,
        let activitySeconds = activity.estimatedDurationSeconds,
        let latestArrivalAt = activity.latestArrivalAt else {
        // 이전 형식의 응답에는 시간 판정에 필요한 값이 없을 수 있다.
        return false
      }

      /// 상세 화면과 같은 기준으로 계산한 활동 일정이다.
      let timing = ActivityTiming(
        departureAt: departureAt,
        walkingSeconds: walkingSeconds,
        activitySeconds: activitySeconds,
        earliestArrivalAt: activity.earliestArrivalAt,
        latestArrivalAt: latestArrivalAt,
        deadline: deadline
      )
      guard !timing.isFeasible else { return false }
      expiredIDs.insert(place.id)
      return true
    }
    self.expiredPlaceIDs.formUnion(expiredIDs)
  }

  /// 목록과 마커에 표시한 장소 또는 직접 연 절약 대안을 기록한다.
  ///
  /// - Parameter alternativeID: 상세에서 직접 연 대안의 장소 ID다.
  mutating func recordExposure(alternativeID: String? = nil) {
    self.seenPlaceIDs.formUnion(self.visiblePlaceIDs)
    if let alternativeID, self.eligiblePlaces.contains(where: { $0.id == alternativeID }) {
      self.seenPlaceIDs.insert(alternativeID)
    }
  }

  /// 이전 묶음의 제외 대상과 이번에 공개하거나 숨긴 장소를 중복 없이 합친다.
  ///
  /// - Parameter previousIDs: 이번 요청에 이미 적용한 제외 ID다.
  /// - Returns: 다음 묶음을 요청할 때 제외할 장소 ID다.
  func exclusions(addingTo previousIDs: [String]) -> [String] {
    self.seenPlaceIDs.union(self.hiddenPlaceIDs).union(previousIDs).sorted()
  }

  /// 남은 후보의 마지막 출발 가능 시각 중 가장 이른 시각을 계산한다.
  ///
  /// - Parameter deadline: 탐색의 최초 마감 시각이다.
  /// - Returns: 해당 시각 직후 목록을 다시 판정해야 하는 기준 시각이다.
  func nextDepartureLimit(deadline: Date) -> Date {
    self.eligiblePlaces.reduce(deadline) { limit, place in
      guard let activity = place.recommendation,
        let walk = activity.walkingDurationSeconds,
        let stay = activity.estimatedDurationSeconds,
        let latest = activity.latestArrivalAt else { return limit }
      /// 입장과 종료 조건을 모두 만족하는 최종 도착 시각이다.
      let arrival = min(latest, deadline.addingTimeInterval(-Double(stay)))
      return min(limit, arrival.addingTimeInterval(-Double(walk)))
    }
  }

  /// 공개한 장소를 숨기고 다음 순위의 후보가 빈자리를 채우도록 한다.
  ///
  /// - Parameter placeID: 관심 없음을 선택한 장소 ID다.
  mutating func hide(placeID: String) {
    guard self.visiblePlaceIDs.contains(placeID) else { return }
    self.hiddenPlaceIDs.insert(placeID)
    self.eligiblePlaces.removeAll { $0.id == placeID }
  }

  /// 더보기로 현재 묶음의 나머지 후보를 한 번에 공개한다.
  mutating func expand() {
    self.advance(count: self.eligiblePlaces.count)
  }

  // MARK: - 기존 지도와 미리보기 호환

  /// 전달받은 후보 중 아직 공개하지 않은 장소가 있는지 확인한다.
  ///
  /// - Parameter count: 표시 가능한 전체 장소 수다.
  /// - Returns: 접힌 상태에서 최초 표시 수보다 후보가 많으면 참이다.
  func canAdvance(count: Int) -> Bool {
    !self.isExpanded && count > Self.initialCount
  }

  /// 기존 더보기 호출에서 펼침 상태를 갱신한다.
  ///
  /// - Parameter count: 표시 가능한 전체 장소 수다.
  mutating func advance(count: Int) {
    guard self.canAdvance(count: count) else { return }
    self.isExpanded = true
  }

  /// 기존 호출부가 보유한 후보에 현재 펼침 상태를 적용한다.
  ///
  /// - Parameter places: 표시 가능한 장소를 서버 순서로 담은 목록이다.
  /// - Returns: 처음에는 최대 세 곳, 펼친 뒤에는 최대 열 곳이다.
  func places(in places: [Place]) -> [Place] {
    Array(places.prefix(self.isExpanded ? Self.maximumCount : Self.initialCount))
  }
}

/// 추천 결과 안내와 사용자가 선택할 수 있는 후속 동작을 결정한다.
nonisolated struct RecommendationResultNotice: Equatable, Sendable {
  /// 검색이 끝난 뒤 결과 시트에 전달할 응답의 종류다.
  enum Outcome: Equatable, Sendable {
    /// 검증된 장소 수와 관계없이 정상 응답을 받았다.
    case success(incomplete: Bool, fallback: Bool)
    /// 검색 조건을 고쳐야 한다.
    case invalid
    /// 도보 조회 실패로 후보를 확정하지 못했다.
    case walkingFailure
    /// 서버가 장소 자료를 읽지 못했다.
    case dataFailure
    /// 통신이나 응답 해석에 실패했다.
    case networkFailure
  }

  /// 목록 위에 표시할 안내 문구다.
  private(set) var message: String?
  /// 최초 마감을 넘겨 시간을 다시 입력해야 하는지 나타낸다.
  private(set) var requiresNewTime = false
  /// 같은 조건과 마감으로 다시 시도할 수 있는지 나타낸다.
  private(set) var canRetry = false
  /// 이번 묶음에 남은 후보를 모두 공개했을 때 새로운 곳을 요청할 수 있다.
  private(set) var canRequestNew = false
  /// 제외한 장소를 다시 검색할 수 있는지 나타낸다.
  private(set) var canRevisit = false
  /// 저장 장소 범위를 전체로 바꿀 수 있는지 나타낸다.
  private(set) var canSearchAll = false

  /// 마감과 응답 종류를 먼저 확인하고 남은 결과에 맞는 안내를 구성한다.
  ///
  /// - Parameters:
  ///   - outcome: 이번 요청의 처리 결과다.
  ///   - page: 시간 판정과 숨김을 적용한 목록이다.
  ///   - remaining: 최초 마감까지 남은 시간이며 단위는 초다.
  ///   - hasExclusions: 이전에 공개하거나 숨긴 장소를 제외하고 요청했는지 나타낸다.
  ///   - savedOnly: 저장 장소만 대상으로 요청했는지 나타낸다.
  init(
    outcome: Outcome,
    page: RecommendationResultsPage,
    remaining: TimeInterval,
    hasExclusions: Bool,
    savedOnly: Bool
  ) {
    guard remaining > 0 else {
      self.requiresNewTime = true
      self.message = "추천 시간이 지났어요."
      return
    }

    /// 처음부터 후보가 없었던 요청에만 재시도를 제공한다.
    let initiallyEmpty = page.eligiblePlaces.isEmpty && page.hiddenPlaceIDs.isEmpty
      && page.expiredPlaceIDs.isEmpty
    if page.eligiblePlaces.isEmpty && !page.hiddenPlaceIDs.isEmpty {
      self.message = "남은 추천이 없어요."
      self.canRequestNew = true
      return
    }

    switch outcome {
    case .invalid:
      self.message = "검색 조건을 확인해 주세요."
    case .walkingFailure:
      self.message = "도보 시간을 확인하지 못했어요."
      self.canRetry = initiallyEmpty
    case .dataFailure:
      self.message = "장소 정보를 불러오지 못했어요."
      self.canRetry = initiallyEmpty
    case .networkFailure:
      self.message = "검색 결과를 불러오지 못했어요."
      self.canRetry = initiallyEmpty
    case let .success(incomplete, fallback):
      /// 일부 도보 미확인과 조건 기준 추천 안내는 함께 표시할 수 있다.
      var lines = [String]()
      if !page.eligiblePlaces.isEmpty {
        if fallback { lines.append("조건 기준 추천이에요.") }
        if incomplete { lines.append("일부 장소의 도보 시간을 확인하지 못했어요.") }
        self.canRequestNew = !page.canExpand
      } else if incomplete && initiallyEmpty {
        lines.append("도보 시간 확인을 마치지 못했어요.")
        self.canRetry = true
      } else {
        self.canRequestNew = !page.expiredPlaceIDs.isEmpty
        self.canRevisit = hasExclusions
        self.canSearchAll = savedOnly
        lines.append(initiallyEmpty ? "조건에 맞는 장소가 없어요." : "남은 추천이 없어요.")
        if remaining >= 420 && !incomplete {
          lines.append("제자리에서 사진 세 장 고르기 · 7분 · 0원")
        }
      }
      self.message = lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
  }
}
